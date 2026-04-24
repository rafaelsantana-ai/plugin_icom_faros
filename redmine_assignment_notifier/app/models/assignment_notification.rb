class AssignmentNotification < ActiveRecord::Base
  belongs_to :user
  belongs_to :issue

  scope :unread,    -> { where(read: false) }
  scope :for_user,  ->(user) { where(user_id: user.id) }
  scope :recent,    -> { order(created_at: :desc).limit(15) }

  # Busca o último comentário (journal com notes) da issue e trunca em 200 chars
  def self.fetch_last_comment(issue)
    journal = issue.journals
                   .where.not(notes: [nil, ''])
                   .order(created_on: :desc)
                   .first
    return nil unless journal

    journal.notes.to_s.truncate(200)
  end
end
