ASSIGNMENT_NOTIFIER_ROOT = File.dirname(File.expand_path(__FILE__))

require File.join(ASSIGNMENT_NOTIFIER_ROOT, 'lib/assignment_notifier/hooks')

Redmine::Plugin.register :redmine_assignment_notifier do
  name        'Redmine Assignment Notifier'
  author      'ICOM Faros'
  description 'Notifica usuários internamente quando uma tarefa é atribuída a eles.'
  version     '1.0.0'
  url         ''
  author_url  ''

  settings default: {
               'polling_interval' => 30,
               'sound_enabled'    => true,
               'sound_type'       => 'double_tone',
               'openai_api_key'   => '',
               'ai_model'         => 'gpt-4o-mini',
               'ai_enabled'       => false
             },
           partial: 'settings/assignment_notifier_settings'

  permission :view_assignment_notifications,   { assignment_notifications: [:mark_read, :mark_all_read, :unread_count] }, public: true
  permission :manage_assignment_notifications, { assignment_notifications_admin: [:index] }, public: true

  menu :admin_menu,
       :assignment_notifier_admin,
       { controller: 'assignment_notifications_admin', action: 'index' },
       caption: 'Notificações',
       html: { class: 'icon' }
end

Rails.application.config.after_initialize do
  require File.join(ASSIGNMENT_NOTIFIER_ROOT, 'lib/assignment_notifier/issue_patch')

  unless Issue.included_modules.include?(AssignmentNotifier::IssuePatch)
    Issue.include AssignmentNotifier::IssuePatch
  end
end
