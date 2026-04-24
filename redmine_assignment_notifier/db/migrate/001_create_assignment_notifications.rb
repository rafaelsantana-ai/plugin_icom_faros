class CreateAssignmentNotifications < ActiveRecord::Migration[5.2]
  def change
    create_table :assignment_notifications do |t|
      t.integer :user_id,      null: false
      t.integer :issue_id,     null: false
      t.boolean :read,         default: false
      t.text    :last_comment

      t.timestamps null: false
    end

    add_index :assignment_notifications, [:user_id, :read]
  end
end
