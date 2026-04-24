Rails.application.routes.draw do
  resources :assignment_notifications, only: [] do
    member do
      patch :mark_read
    end

    collection do
      patch :mark_all_read
      get   :unread_count
      get   :dropdown
    end
  end

  get 'admin/assignment_notifier',
      to:  'assignment_notifications_admin#index',
      as:  'assignment_notifier_admin'
end
