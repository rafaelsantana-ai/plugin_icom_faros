READMINE_DASHBOARD_ROOT = File.dirname(File.expand_path(__FILE__))
require File.join(READMINE_DASHBOARD_ROOT, 'lib/redmine_dashboard/access')

Redmine::Plugin.register :readmine_dashboard do
  name        'Redmine Dashboard'
  author      'iCom/Faros'
  description 'Dashboard administrativo por JOB'
  version     '2.0.0'

  settings default: {
             'allowed_group_ids' => [],
             'allow_personalization' => '1',
             'default_widgets' => '["job_radar","side_overview","task_list"]'
           },
           partial: 'settings/readmine_dashboard_settings'

  permission :view_admin_dashboard,
             { admin_dashboard: [:index, :update_preferences] },
             public: false

  menu :top_menu, :dashboard_home,
       { controller: 'admin_dashboard', action: 'index' },
       caption: 'Dashboard',
       if: Proc.new {
         RedmineDashboard::Access.user_can_access?(User.current)
       }
end

Rails.application.config.after_initialize do
  begin
    require File.join(READMINE_DASHBOARD_ROOT, 'lib/redmine_dashboard/issue_patch')
    unless Issue.included_modules.include?(RedmineDashboard::IssuePatch)
      Issue.include RedmineDashboard::IssuePatch
    end
  rescue => e
    Rails.logger.warn "[readmine_dashboard] IssuePatch nao carregado: #{e.message}"
  end
end
