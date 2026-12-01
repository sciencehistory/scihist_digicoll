class AiConversationFeedbackOptionalUserAndPatron < ActiveRecord::Migration[8.1]
  def change
    change_column_null :oral_history_ai_conversation_feedbacks, :user_id, true
    add_reference :oral_history_ai_conversation_feedbacks, :patron, null: true,
      foreign_key: { to_table: :oral_history_requester_emails }
  end
end
