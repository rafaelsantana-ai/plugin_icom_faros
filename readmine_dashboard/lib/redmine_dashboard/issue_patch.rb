module RedmineDashboard
  module IssuePatch
    def self.included(base)
      base.after_save :invalidate_dashboard_cache
    end

    private

    def invalidate_dashboard_cache
      if Rails.cache.respond_to?(:delete_matched)
        Rails.cache.delete_matched('readmine_admin_dashboard_v3_user_*')
        Rails.cache.delete_matched('readmine_admin_dashboard_v4_user_*')
      end
    rescue => e
      Rails.logger.error "[ReadmineDashboard] Cache invalidation error: #{e.message}"
    end
  end
end
