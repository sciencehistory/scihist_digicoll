require 'rails_helper'

describe Work::TextPage do
  describe ".compile" do
    let(:with_text) { create(:asset, position: 1, transcription: "by a person", handwriting_transcription: "by Gemini") }
    let(:child_work) { create(:public_work, position: 2) }
    let(:without_text) { create(:asset, position: 3, transcription: "") }
    let(:last_page) { create(:asset, position: 4, transcription: "the end") }
    let(:work) { create(:public_work, members: [with_text, child_work, without_text, last_page]) }

    # As the work show page passes it, with `includes` and strict loading.
    let(:members_scope) { work.ordered_viewable_members(current_user: nil) }

    it "numbers every member in order, but only returns pages with text" do
      pages = described_class.compile(members_scope, accessor: :transcription)

      expect(pages.map { |p| [p.friendlier_id, p.page_label, p.text] }).to eq([
        [with_text.friendlier_id, "Image 1", "by a person"],
        [last_page.friendlier_id, "Image 4", "the end"]
      ])
    end

    it "reads handwriting_transcription from derived_metadata_jsonb" do
      pages = described_class.compile(members_scope, accessor: :handwriting_transcription)

      expect(pages.map(&:text)).to eq(["by Gemini"])
    end
  end
end
