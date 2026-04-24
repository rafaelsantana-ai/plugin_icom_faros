class AssignmentNotificationsAdminController < ApplicationController
  before_action :require_admin

  def index
    @notifications = AssignmentNotification
                       .includes(:user, issue: :project)
                       .order(created_at: :desc)
                       .paginate(page: params[:page], per_page: 25)

    @total_unread = AssignmentNotification.unread.count
    @total_today  = AssignmentNotification.where(created_at: Date.today.all_day).count
  end
end
