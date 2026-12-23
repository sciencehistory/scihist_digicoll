require "rails_helper"

describe OralHistoryConversationFeedbackController, type: :controller do
  let(:conversation) { create(:ai_conversation, status: :success, answer_json: {}) }
  let(:feedback_params) { { id: conversation.external_id, feedback: { rating: "4", comment: "useful" } } }

  it "anonymous user can create feedback" do
    expect {
      post :create, params: feedback_params
    }.to change(OralHistory::AiConversationFeedback, :count).by(1)

    feedback = OralHistory::AiConversationFeedback.last
    expect(feedback.user).to be_nil
    expect(feedback.rating).to eq 4
  end

  it "records signed-in patron on feedback" do
    patron = create(:patron)
    sign_in patron

    post :create, params: feedback_params
    expect(OralHistory::AiConversationFeedback.last.patron).to eq patron
  end
end
