module AssignmentNotifier
  module IssuePatch
    def self.included(base)
      base.after_save :create_assignment_notification
    end

    private

    def create_assignment_notification
      return unless assigned_to_id_previously_changed?

      new_assignee_id = assigned_to_id
      old_assignee_id = assigned_to_id_previously_was

      return if new_assignee_id.blank?
      return if new_assignee_id == old_assignee_id

      notification = AssignmentNotification.create!(
        user_id:      new_assignee_id,
        issue_id:     id,
        read:         false,
        last_comment: AssignmentNotification.fetch_last_comment(self)
      )

      generate_ai_summary(notification, self)
    rescue => e
      Rails.logger.error "[AssignmentNotifier] Erro ao criar notificação: #{e.message}"
    end

    def generate_ai_summary(notification, issue)
      settings   = Setting.plugin_redmine_assignment_notifier || {}
      ai_enabled = settings['ai_enabled'].to_s == 'true' || settings['ai_enabled'] == '1'
      return unless ai_enabled

      api_key = settings['openai_api_key'].to_s.strip
      return if api_key.blank?

      model   = settings['ai_model'].presence || 'gpt-4o-mini'
      service = AssignmentNotifier::OpenaiService.new(api_key, model)
      summary = service.analyze_issue(issue)

      notification.update_column(:ai_summary, summary) if summary
    rescue => e
      Rails.logger.error "[AssignmentNotifier] Erro ao gerar resumo IA: #{e.message}"
    end
  end
end
