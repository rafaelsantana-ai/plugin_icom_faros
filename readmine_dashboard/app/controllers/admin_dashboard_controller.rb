class AdminDashboardController < ApplicationController
  before_action :require_login
  before_action :check_permission
  before_action :load_dashboard_preference

  JOB_TRACKER_NAME = 'JOB'.freeze
  REWORK_LIGHT = 'light'.freeze
  REWORK_MODERATE = 'moderate'.freeze
  REWORK_SEVERE = 'severe'.freeze

  def index
    saved_filter = @dashboard_preference.admin_filter_state
    @personalization_enabled = RedmineDashboard::Access.personalization_enabled?
    @enabled_widgets = @dashboard_preference.enabled_widgets

    @page = [(params[:page] || 1).to_i, 1].max
    @project_tab = resolve_filter_value(:pt, saved_filter[:project_tab])
    @status_filter = resolve_filter_value(:st, saved_filter[:status_filter])
    @selected_radar_job_id = resolve_radar_job_id(saved_filter[:radar_job_id])
    @selected_job_ids = resolve_selected_job_ids(saved_filter[:job_ids])

    @job_options = visible_job_scope.to_a
    @selected_jobs = @job_options.select { |job| @selected_job_ids.include?(job.id) }
    @selected_job_ids = @selected_jobs.map(&:id)
    normalize_selected_radar_job_id
    normalize_filter_values

    if @selected_job_ids.empty?
      persist_filter_state
      @data = empty_data.merge(generated_at: Time.current, selected_jobs: [])
      return
    end

    Rails.cache.delete(cache_key) if params[:force] == '1'
    @data = Rails.cache.fetch(cache_key, expires_in: 15.minutes) do
      build_admin_data(@page, @project_tab, @status_filter, @selected_jobs)
    end
    persist_filter_state
  rescue => e
    Rails.logger.warn "[readmine_dashboard] Failed to load admin dashboard: #{e.message}"
    @data = empty_data
  end

  def update_preferences
    unless RedmineDashboard::Access.personalization_enabled?
      redirect_back_dashboard and return
    end

    widgets = Array(params[:widgets]).map(&:to_s) & DashboardPreference::ALL_WIDGETS
    @dashboard_preference.widgets = widgets.to_json
    @dashboard_preference.save(validate: false)

    redirect_back_dashboard
  rescue => e
    Rails.logger.warn "[readmine_dashboard] Falha ao salvar preferencia pessoal: #{e.message}"
    redirect_back_dashboard
  end

  private

  def load_dashboard_preference
    @dashboard_preference = DashboardPreference.for_user(User.current)
  end

  def check_permission
    deny_access unless RedmineDashboard::Access.user_can_access?(User.current)
  end

  def user_has_permission?(permission)
    User.current.memberships.flat_map(&:roles).uniq.any? { |role| role.has_permission?(permission) }
  rescue
    false
  end

  def cache_key
    job_ids = @selected_job_ids.sort.join('-')
    "readmine_admin_dashboard_v5_user_#{User.current.id}_page_#{@page}_pt_#{@project_tab}_st_#{@status_filter}_jobs_#{job_ids}"
  end

  def job_tracker_id
    @job_tracker_id ||= begin
      tracker = Tracker.find_by(name: JOB_TRACKER_NAME)
      tracker ? tracker.id : nil
    end
  end

  def visible_job_scope
    return empty_issue_scope unless job_tracker_id

    scope = Issue.visible(User.current)
                 .joins(:tracker, :project, :status)
                 .includes(:project)
                 .where(trackers: { id: job_tracker_id })
                 .where("#{IssueStatus.table_name}.is_closed = ?", false)
    scope.order("#{Project.table_name}.name ASC, #{Issue.table_name}.id DESC")
  end

  def empty_data
    {
      generated_at: Time.current,
      project_tab: nil,
      selected_jobs: [],
      selected_radar_job_id: nil,
      job_completion: [],
      rework_summary: empty_rework_summary,
      available_statuses: [],
      by_project: [],
      summary: { total_open: 0, total_overdue: 0, closed_month: 0, total_assignees: 0 },
      task_list: [],
      total_tasks: 0,
      total_pages: 0,
      current_page: 1
    }
  end

  def build_admin_data(page, project_tab = nil, status_filter = nil, selected_jobs = [])
    today = Date.today
    per_page = 25
    if selected_jobs.empty?
      return empty_data.merge(generated_at: Time.current, selected_jobs: serialize_selected_jobs(selected_jobs))
    end

    selected_job_ids = selected_jobs.map(&:id)
    visible_job_items = Issue.visible(User.current)
                             .joins(:status, :project)
                             .where("issues.id IN (:job_ids) OR issues.root_id IN (:job_ids)", job_ids: selected_job_ids)
                             .includes(:status, :project)
    base = Issue.joins(:status, :priority, :project).where(id: visible_job_items.select(:id))

    total_open = base.where("#{IssueStatus.table_name}.is_closed = ?", false).count
    total_overdue = base.where("#{IssueStatus.table_name}.is_closed = ?", false)
                        .where("#{Issue.table_name}.due_date < ?", today).count
    closed_month = base.where("#{IssueStatus.table_name}.is_closed = ?", true)
                       .where("#{Issue.table_name}.closed_on >= ?", today.beginning_of_month).count
    total_assignees = base.where("#{IssueStatus.table_name}.is_closed = ?", false)
                          .where.not("#{Issue.table_name}.assigned_to_id" => nil)
                          .distinct.count("#{Issue.table_name}.assigned_to_id")

    by_project = base.where("#{IssueStatus.table_name}.is_closed = ?", false)
                     .group("#{Project.table_name}.name")
                     .order(compat_sql('COUNT(*) DESC'))
                     .count("#{Issue.table_name}.id")
                     .map { |name, count| { name: name, count: count } }

    task_query = base.order(
      compat_sql(
        "#{IssueStatus.table_name}.is_closed ASC, " \
        "#{Issue.table_name}.due_date ASC, " \
        "#{Issue.table_name}.updated_on DESC"
      )
    )
    task_query = task_query.where("#{Project.table_name}.name = ?", project_tab) if project_tab.present?

    available_statuses = task_query.distinct.pluck("#{IssueStatus.table_name}.name").sort
    task_query = task_query.where("#{IssueStatus.table_name}.name = ?", status_filter) if status_filter.present?

    total_tasks = task_query.count
    issue_ids = task_query.distinct.pluck("#{Issue.table_name}.id")
    rework_map = build_rework_map(issue_ids)
    total_pages = (total_tasks.to_f / per_page).ceil
    task_list = task_query.offset((page - 1) * per_page).limit(per_page)
                          .preload(:project, :status, :priority, :assigned_to, :author)
                          .map { |issue| serialize_task(issue, today, rework_map[issue.id]) }

    {
      generated_at: Time.current,
      project_tab: project_tab,
      selected_jobs: serialize_selected_jobs(selected_jobs),
      selected_radar_job_id: @selected_radar_job_id,
      job_completion: build_job_completion_data(selected_jobs, visible_job_items.to_a),
      rework_summary: build_rework_summary(issue_ids, rework_map),
      available_statuses: available_statuses,
      summary: {
        total_open: total_open,
        total_overdue: total_overdue,
        closed_month: closed_month,
        total_assignees: total_assignees
      },
      by_project: by_project,
      task_list: task_list,
      total_tasks: total_tasks,
      total_pages: total_pages,
      current_page: page
    }
  end

  def build_job_completion_data(selected_jobs, visible_job_items)
    selected_jobs_by_id = selected_jobs.each_with_object({}) { |job, hash| hash[job.id] = job }
    grouped_items = Hash.new { |hash, key| hash[key] = [] }

    visible_job_items.each do |issue|
      job_id = selected_jobs_by_id.key?(issue.root_id) ? issue.root_id : issue.id
      grouped_items[job_id] << issue if selected_jobs_by_id.key?(job_id)
    end

    selected_jobs.map do |job|
      issues = grouped_items[job.id]
      total = issues.size
      done = issues.count { |issue| issue.status.name == 'Done' }
      pct = total > 0 ? ((done.to_f / total) * 100).round : 0

      {
        id: job.id,
        subject: job.subject,
        project: job.project.name,
        total: total,
        done: done,
        pending: total - done,
        pct: pct
      }
    end
  end

  def serialize_selected_jobs(jobs)
    jobs.map do |job|
      {
        id: job.id,
        subject: job.subject,
        project: job.project.name
      }
    end
  end

  def serialize_task(issue, today, rework = nil)
    days = issue.due_date ? (issue.due_date - today).to_i : nil

    {
      id: issue.id,
      subject: issue.subject,
      project: issue.project.name,
      project_id: issue.project.id,
      status: issue.status.name,
      is_closed: issue.status.is_closed,
      priority: issue.priority.name,
      priority_pos: issue.priority.position,
      author: safe_user_name(issue.author),
      assignee: safe_user_name(issue.assigned_to),
      due_date: issue.due_date,
      updated_on: issue.updated_on,
      last_activity: issue.updated_on,
      days_overdue: (days && days < 0) ? days.abs : nil,
      days_until: (days && days >= 0) ? days : nil,
      rework_level: rework && rework[:level],
      rework_count: rework && rework[:count].to_i,
      rework_total_drop: rework && rework[:total_drop].to_i,
      rework_label: rework && rework[:label],
      rework_details: rework && rework[:details]
    }
  end

  def empty_rework_summary
    {
      affected: 0,
      light: 0,
      moderate: 0,
      severe: 0
    }
  end

  def build_rework_summary(issue_ids, rework_map)
    summary = empty_rework_summary

    issue_ids.each do |issue_id|
      rework = rework_map[issue_id]
      next unless rework

      summary[:affected] += 1
      summary[rework[:level].to_sym] += 1 if rework[:level]
    end

    summary
  end

  def build_rework_map(issue_ids)
    return {} if issue_ids.empty?

    progress_map = status_progress_map
    transitions = JournalDetail.joins(:journal)
                               .where(property: 'attr', prop_key: 'status_id')
                               .where(journals: { journalized_type: 'Issue', journalized_id: issue_ids })
                               .order('journals.journalized_id ASC, journals.created_on ASC, journal_details.id ASC')
                               .pluck('journals.journalized_id', 'journal_details.old_value', 'journal_details.value')

    grouped = Hash.new { |hash, key| hash[key] = [] }
    transitions.each do |issue_id, old_value, new_value|
      old_status_id = old_value.to_i
      new_status_id = new_value.to_i
      next if old_status_id.zero? || new_status_id.zero?

      grouped[issue_id] << [old_status_id, new_status_id]
    end

    grouped.each_with_object({}) do |(issue_id, issue_transitions), hash|
      payload = classify_rework(issue_transitions, progress_map)
      hash[issue_id] = payload if payload
    end
  end

  def classify_rework(transitions, progress_map)
    rework_events = []
    transitions.each do |old_status_id, new_status_id|
      old_progress = progress_map[old_status_id]
      new_progress = progress_map[new_status_id]
      next unless old_progress && new_progress
      next unless new_progress[:score] < old_progress[:score]

      drop = old_progress[:ratio] - new_progress[:ratio]
      rework_events << {
        from: old_progress[:name],
        to: new_progress[:name],
        from_ratio: old_progress[:ratio],
        to_ratio: new_progress[:ratio],
        drop: drop > 0 ? drop : 5
      }
    end

    return nil if rework_events.empty?

    count = rework_events.size
    total_drop = rework_events.inject(0) { |memo, event| memo + event[:drop].to_i }
    max_drop = rework_events.map { |event| event[:drop] }.max.to_i
    fallback_from_final = rework_events.any? { |event| event[:from_ratio] >= 80 && event[:to_ratio] <= 40 }
    last_event = rework_events.last

    level, label =
      if count >= 3 || total_drop >= 90 || max_drop >= 50 || fallback_from_final
        [REWORK_SEVERE, 'Grave']
      elsif count >= 2 || total_drop >= 40 || max_drop >= 30
        [REWORK_MODERATE, 'Moderado']
      else
        [REWORK_LIGHT, 'Leve']
      end

    {
      level: level,
      label: label,
      count: count,
      total_drop: total_drop,
      details: "#{count} retorno(s); maior queda: #{max_drop} pts; ultimo: #{last_event[:from]} -> #{last_event[:to]}"
    }
  end

  def status_progress_map
    @status_progress_map ||= IssueStatus.order(:position).each_with_object({}) do |status, hash|
      ratio = status.is_closed? ? 100 : status.default_done_ratio.to_i
      hash[status.id] = {
        name: status.name,
        ratio: ratio,
        score: (ratio * 1000) + status.position
      }
    end
  end

  def resolve_filter_value(param_key, saved_value)
    return nil if params[:reset] == '1'
    return compact_param(params[param_key]) if params.key?(param_key)

    saved_value
  end

  def resolve_selected_job_ids(saved_ids)
    return [] if params[:reset] == '1'

    if params[:job_filter_submitted] == '1'
      return Array(params[:job_ids]).map(&:to_i).reject(&:zero?).uniq
    end

    Array(saved_ids).map(&:to_i).reject(&:zero?).uniq
  end

  def resolve_radar_job_id(saved_id)
    return nil if params[:reset] == '1'
    return params[:rj].to_i if compact_param(params[:rj])

    saved_id
  end

  def normalize_selected_radar_job_id
    @selected_radar_job_id = @selected_job_ids.include?(@selected_radar_job_id.to_i) ? @selected_radar_job_id.to_i : @selected_job_ids.first
  end

  def normalize_filter_values
    visible_project_names = @selected_jobs.map { |job| job.project.name }.uniq
    @project_tab = nil unless compact_param(@project_tab) && visible_project_names.include?(@project_tab)

    return unless @selected_job_ids.any?

    selected_job_set = @selected_job_ids
    visible_statuses = Issue.visible(User.current)
                           .joins(:status, :project)
                           .where("issues.id IN (:job_ids) OR issues.root_id IN (:job_ids)", job_ids: selected_job_set)
                           .distinct
                           .pluck("#{IssueStatus.table_name}.name")
    @status_filter = nil unless compact_param(@status_filter) && visible_statuses.include?(@status_filter)
  rescue => e
    Rails.logger.warn "[readmine_dashboard] Falha ao normalizar filtros: #{e.message}"
    @project_tab = nil if compact_param(@project_tab)
    @status_filter = nil if compact_param(@status_filter)
  end

  def persist_filter_state
    @dashboard_preference.save_admin_filter_state!(
      job_ids: @selected_job_ids,
      project_tab: @project_tab,
      status_filter: @status_filter,
      radar_job_id: @selected_radar_job_id
    )
  rescue
    nil
  end

  def empty_issue_scope
    if Issue.respond_to?(:none)
      Issue.none
    else
      Issue.where('1=0')
    end
  end

  def compat_sql(sql)
    Arel.respond_to?(:sql) ? Arel.sql(sql) : sql
  end

  def safe_user_name(user)
    user && user.respond_to?(:name) ? user.name : '-'
  end

  def compact_param(value)
    string = value.to_s.strip
    string.empty? ? nil : string
  end

  def redirect_back_dashboard
    redirect_to dashboard_home_path(
      page: compact_param(params[:page]) || 1,
      pt: compact_param(params[:pt]),
      st: compact_param(params[:st]),
      rj: compact_param(params[:rj]),
      job_ids: Array(params[:job_ids]).map(&:to_i).reject(&:zero?).uniq
    )
  end
end
