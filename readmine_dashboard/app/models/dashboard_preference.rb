class DashboardPreference < ActiveRecord::Base
  belongs_to :user

  ALL_WIDGETS = %w[job_radar side_overview task_list].freeze

  def self.for_user(user)
    find_or_initialize_by(user_id: user.id)
  rescue => e
    Rails.logger.warn "[readmine_dashboard] DashboardPreference indisponível: #{e.message}"
    new(user_id: user.id)
  end

  def enabled_widgets
    defaults = RedmineDashboard::Access.default_widgets rescue ALL_WIDGETS
    return defaults if widgets.blank?

    parsed = JSON.parse(widgets) rescue defaults
    parsed = defaults unless parsed.is_a?(Array)
    parsed.map(&:to_s) & ALL_WIDGETS
  end

  def widget_enabled?(name)
    enabled_widgets.include?(name.to_s)
  end

  def monitored_project_ids
    raw = parse_project_ids
    return [] if raw.blank?
    return raw if raw.is_a?(Array)
    return [] unless raw.is_a?(Hash)

    Array(raw['project_ids']).map(&:to_i).reject(&:zero?).uniq
  rescue
    []
  end

  def admin_filter_state
    raw = parse_project_ids
    if raw.is_a?(Hash)
      {
        job_ids: Array(raw['job_ids']).map(&:to_i).reject(&:zero?).uniq,
        project_tab: compact_string(raw['project_tab']),
        status_filter: compact_string(raw['status_filter']),
        radar_job_id: nonzero_or_nil(raw['radar_job_id'])
      }
    else
      {
        job_ids: [],
        project_tab: nil,
        status_filter: nil,
        radar_job_id: nil
      }
    end
  rescue
    {
      job_ids: [],
      project_tab: nil,
      status_filter: nil,
      radar_job_id: nil
    }
  end

  def save_admin_filter_state!(state = {})
    payload = parse_project_ids
    payload = {} unless payload.is_a?(Hash)

    payload['job_ids'] = Array(state[:job_ids]).map(&:to_i).reject(&:zero?).uniq
    payload['project_tab'] = compact_string(state[:project_tab])
    payload['status_filter'] = compact_string(state[:status_filter])
    payload['radar_job_id'] = nonzero_or_nil(state[:radar_job_id])

    self.project_ids = payload.to_json
    save(validate: false)
  rescue => e
    Rails.logger.warn "[readmine_dashboard] Nao foi possivel salvar preferencia do dashboard: #{e.message}"
    false
  end

  private

  def parse_project_ids
    return nil if project_ids.blank?
    JSON.parse(project_ids)
  end

  def compact_string(value)
    string = value.to_s.strip
    string.empty? ? nil : string
  end

  def nonzero_or_nil(value)
    int = value.to_i
    int.zero? ? nil : int
  end
end
