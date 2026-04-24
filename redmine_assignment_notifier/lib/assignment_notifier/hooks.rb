module AssignmentNotifier
  class Hooks < Redmine::Hook::ViewListener
    # Injeta meta tags com settings, stylesheet e javascript no <head>
    def view_layouts_base_html_head(context = {})
      settings = Setting.plugin_redmine_assignment_notifier || {}
      interval = (settings['polling_interval'] || 30).to_i
      sound    = settings['sound_enabled'].to_s != 'false'

      sound_type = settings['sound_type'] || 'double_tone'

      tags  = %(<meta name="an-polling-interval" content="#{interval}">\n)
      tags += %(<meta name="an-sound-enabled" content="#{sound}">\n)
      tags += %(<meta name="an-sound-type" content="#{sound_type}">\n)
      tags += stylesheet_link_tag('assignment_notifier', plugin: 'redmine_assignment_notifier')
      tags += javascript_include_tag('assignment_notifier', plugin: 'redmine_assignment_notifier')
      tags
    end

    # Renderiza o sino no rodapé do body (apenas para usuários logados)
    def view_layouts_base_body_bottom(context = {})
      return '' unless User.current.logged?

      notifications = AssignmentNotification
                        .unread
                        .for_user(User.current)
                        .recent
                        .includes(:issue)

      unread_count = AssignmentNotification
                       .unread
                       .for_user(User.current)
                       .count

      context[:controller].view_context.render(
        partial: 'assignment_notifications/bell',
        locals:  { notifications: notifications, unread_count: unread_count }
      )
    end
  end
end
