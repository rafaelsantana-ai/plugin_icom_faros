class AddAiSummaryToAssignmentNotifications < ActiveRecord::Migration[5.2]
  def change
    add_column :assignment_notifications, :ai_summary, :text
  end
end
