DashboardPreferencesMigrationBase =
  if ActiveRecord::VERSION::MAJOR >= 5
    ActiveRecord::Migration[4.2]
  else
    ActiveRecord::Migration
  end

class CreateDashboardPreferences < DashboardPreferencesMigrationBase
  def up
    return if table_exists?(:dashboard_preferences)

    create_table :dashboard_preferences do |t|
      t.integer :user_id, null: false
      t.text    :widgets
      t.text    :project_ids
      t.timestamps null: true
    end

    unless index_exists?(:dashboard_preferences, :user_id)
      add_index :dashboard_preferences, :user_id, unique: true
    end
  end

  def down
    drop_table :dashboard_preferences if table_exists?(:dashboard_preferences)
  end
end
