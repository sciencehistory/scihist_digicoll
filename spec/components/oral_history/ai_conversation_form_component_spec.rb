require "rails_helper"

describe OralHistory::AiConversationFormComponent, type: :component do
  it "renders without error message by default" do
    render_inline described_class.new
    expect(page).to have_css("textarea[data-ai-conversation-q]")
    expect(page).to have_checked_field("include_restricted")
    expect(page).not_to have_css(".alert-danger")
  end

  it "defaults checkbox from last submitted choice in session" do
    vc_test_controller.session[described_class::INCLUDE_RESTRICTED_SESSION_KEY] = false
    render_inline described_class.new
    expect(page).to have_unchecked_field("include_restricted")
  end

  it "restores question, checkbox, and error from flash" do
    vc_test_controller.flash[described_class::FLASH_KEY] = { "q" => "polymers?", "include_restricted" => "0", "error" => "Verification failed" }
    render_inline described_class.new
    expect(page).to have_field("q", with: "polymers?")
    expect(page).to have_unchecked_field("include_restricted")
    expect(page).to have_css(".alert-danger", text: "Verification failed")
  end
end
