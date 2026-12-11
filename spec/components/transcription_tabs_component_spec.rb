require 'rails_helper'

describe TranscriptionTabsComponent, type: :component do
  let(:feature_flag) { true }
  let(:members) do
    [
      create(:asset, handwriting_transcription: "First page\nof handwriting", transcription: "by a person"),
      create(:asset, handwriting_transcription: "Second page of handwriting")
    ]
  end
  let(:text_extraction_mode) { "handwriting_transcription" }
  let(:handwriting_transcription_request) { Work::HandwritingTranscriptionRequest.new(status: "success") }
  let(:suppress_handwriting_transcription_display) { false }
  let(:work) do
    create(:public_work,
      members: members,
      text_extraction_mode: text_extraction_mode,
      handwriting_transcription_request: handwriting_transcription_request,
      suppress_handwriting_transcription_display: suppress_handwriting_transcription_display)
  end

  before do
    allow(ScihistDigicoll::Env).to receive(:lookup).and_call_original
    allow(ScihistDigicoll::Env).to receive(:lookup).with(:gemini_htr_transcripts_feature_flag).and_return(feature_flag)
  end

  def render_tabs
    render_inline(described_class.new(work: work, members_scope: work.members.order(:position))) { "description content" }
  end

  it "shows an AI Transcription tab next to the Transcription tab, with a warning and each page's text" do
    render_tabs

    expect(page).to have_link("Transcription", exact: true, href: "#transcription")
    expect(page).to have_link("AI Transcription", href: "#handwriting-transcription")

    panel = page.find("#handwriting-transcription")
    expect(panel).to have_text("generated automatically by AI")
    expect(panel).to have_css("h3.text-page-separator", count: 2)
    expect(panel).to have_css("p", text: "First page")
    expect(panel).to have_text("Second page of handwriting")
  end

  describe "database queries" do
    def queries_while_rendering
      work # create the work and members first, so we count only the component's queries
      queries = []
      callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { render_tabs }
      queries
    end

    it "fetches every kind of text in one query" do
      queries = queries_while_rendering

      expect(queries.length).to eq 1
      expect(queries.first).to include("'handwriting_transcription'")
    end

    describe "with the work not in handwriting_transcription mode" do
      let(:text_extraction_mode) { "ocr" }

      it "leaves handwriting transcriptions out of that query" do
        queries = queries_while_rendering

        expect(queries.length).to eq 1
        expect(queries.first).not_to include("'handwriting_transcription'")
      end
    end
  end

  describe "with no handwriting transcriptions" do
    let(:members) { [create(:asset, transcription: "by a person")] }

    it "has no AI Transcription tab" do
      render_tabs

      expect(page).to have_link("Transcription", exact: true)
      expect(page).not_to have_link("AI Transcription")
      expect(page).not_to have_css("#handwriting-transcription")
    end
  end

  describe "with a request that failed" do
    let(:handwriting_transcription_request) { Work::HandwritingTranscriptionRequest.new(status: "failure", error: "Gemini was down") }

    it "still shows the transcripts the work has" do
      render_tabs
      expect(page).to have_link("AI Transcription", href: "#handwriting-transcription")
    end
  end

  describe "with no request on record" do
    let(:handwriting_transcription_request) { nil }

    it "has no AI Transcription tab" do
      render_tabs
      expect(page).not_to have_link("AI Transcription")
    end
  end

  describe "with the work not in handwriting_transcription mode" do
    let(:text_extraction_mode) { "ocr" }

    it "has no AI Transcription tab" do
      render_tabs
      expect(page).not_to have_link("AI Transcription")
    end
  end

  describe "with the handwriting transcription hidden from the public" do
    let(:suppress_handwriting_transcription_display) { true }

    it "has no AI Transcription tab, but still shows the transcription by a person" do
      render_tabs

      expect(page).to have_link("Transcription", exact: true)
      expect(page).not_to have_link("AI Transcription")
      expect(page).not_to have_css("#handwriting-transcription")
    end
  end

  describe "with the feature flag off" do
    let(:feature_flag) { false }

    it "has no AI Transcription tab" do
      render_tabs

      expect(page).not_to have_link("AI Transcription")
      expect(page).not_to have_css("#handwriting-transcription")
    end
  end
end
