module RedmineDashboard
  module Access
    module_function

    def settings
      raw = Setting.respond_to?(:plugin_readmine_dashboard) ? Setting.plugin_readmine_dashboard : {}
      raw.is_a?(Hash) ? raw : {}
    rescue
      {}
    end

    def allowed_group_ids
      normalize_array(settings['allowed_group_ids']).map(&:to_i).reject(&:zero?).uniq
    end

    def personalization_enabled?
      value = settings['allow_personalization']
      value.to_s != '0' && value.to_s != 'false'
    end

    def default_widgets
      widgets = parse_json_array(settings['default_widgets'])
      widgets = DashboardPreference::ALL_WIDGETS if widgets.empty?
      widgets & DashboardPreference::ALL_WIDGETS
    rescue
      DashboardPreference::ALL_WIDGETS
    end

    def user_can_access?(user)
      return false unless user && user.respond_to?(:logged?) && user.logged?
      return true if user.respond_to?(:admin?) && user.admin?

      allowed = allowed_group_ids
      user_ids = user_group_ids(user)

      if allowed.any?
        (user_ids & allowed).any?
      else
        user_roles(user).any? { |role| role.has_permission?(:view_admin_dashboard) }
      end
    rescue
      false
    end

    def user_roles(user)
      memberships = user.respond_to?(:memberships) ? user.memberships : []
      memberships.flat_map(&:roles).uniq
    rescue
      []
    end

    def user_group_ids(user)
      if user.respond_to?(:groups)
        Array(user.groups).map(&:id)
      elsif user.respond_to?(:group_ids)
        Array(user.group_ids).map(&:to_i)
      else
        []
      end
    rescue
      []
    end

    def normalize_array(value)
      case value
      when Array
        value
      when String
        value.split(',').map { |item| item.to_s.strip }.reject(&:empty?)
      else
        []
      end
    end

    def parse_json_array(value)
      return value if value.is_a?(Array)
      return [] if value.to_s.strip.empty?

      parsed = JSON.parse(value)
      parsed.is_a?(Array) ? parsed.map(&:to_s) : []
    rescue
      []
    end
  end
end
