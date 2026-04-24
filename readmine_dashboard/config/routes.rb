get '/dashboard', to: 'admin_dashboard#index', as: 'dashboard_home'
post '/dashboard/preferences', to: 'admin_dashboard#update_preferences', as: 'dashboard_preferences'
