require 'rails_helper'

describe Work::TextPage do
  describe ".compile" do
    let(:with_text) { create(:asset, position: 1, transcription: "by a person", handwriting_transcription: "by Gemini") }
    let(:child_work) { create(:public_work, position: 2) }
    let(:without_text) { create(:asset, position: 3, transcription: "") }
    let(:last_page) { create(:asset, position: 4, transcription: "the end", english_translation: "translated") }
    let(:work) { create(:public_work, members: [with_text, child_work, without_text, last_page]) }

    # As the work show page passes it, with `includes` and strict loading.
    let(:members_scope) { work.ordered_viewable_members(current_user: nil) }

    it "numbers every member in order, but only returns pages with text" do
      pages = described_class.compile(members_scope, accessors: [:transcription])[:transcription]

      expect(pages.map { |p| [p.friendlier_id, p.page_label, p.text] }).to eq([
        [with_text.friendlier_id, "Image 1", "by a person"],
        [last_page.friendlier_id, "Image 4", "the end"]
      ])
    end

    it "fetches every kind of text asked for in a single query" do
      members_scope # create the work and members first, so we count only compile's queries
      work

      queries = []
      callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }
      texts = ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        described_class.compile(members_scope, accessors: [:transcription, :handwriting_transcription, :english_translation])
      end

      expect(queries.length).to eq 1
      expect(texts.transform_values { |pages| pages.map(&:page_label) }).to eq(
        transcription: ["Image 1", "Image 4"],
        handwriting_transcription: ["Image 1"],
        english_translation: ["Image 4"]
      )
    end

    it "reads handwriting_transcription from derived_metadata_jsonb" do
      pages = described_class.compile(members_scope, accessors: [:handwriting_transcription])[:handwriting_transcription]

      expect(pages.map(&:text)).to eq(["by Gemini"])
    end
  end
end
