class AssignmentNotificationsController < ApplicationController
  before_action :require_login

  def mark_read
    notification = AssignmentNotification.find_by(id: params[:id], user_id: User.current.id)

    if notification
      notification.update(read: true)
      flash[:notice] = 'Notificação marcada como lida.'
    end

    redirect_back(fallback_location: home_path)
  end

  def mark_all_read
    AssignmentNotification
      .unread
      .for_user(User.current)
      .update_all(read: true)

    flash[:notice] = 'Todas as notificações foram marcadas como lidas.'
    redirect_back(fallback_location: home_path)
  end

  def unread_count
    count = AssignmentNotification
              .unread
              .for_user(User.current)
              .count

    render json: { count: count }
  end

  def dropdown
    @notifications = AssignmentNotification
                       .unread
                       .for_user(User.current)
                       .recent
                       .includes(:issue)

    @unread_count = @notifications.size

    render partial: 'dropdown_list', locals: { notifications: @notifications, unread_count: @unread_count }
  end
end
