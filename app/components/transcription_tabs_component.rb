# The tabs for Description/Transcription/AI Transcription/Translation on Work show page,
# also including the actual content for Transcription, AI Transcription and Translation -- the
# "Description" ccontent is  passed in as a content block!
#
#    render TranscriptionTabsComponent(work: work, members_scope: ordered_members) do
#       # description tab content
#    end
#
# Texts are plucked straight from the database, so this works for any number of members.
class TranscriptionTabsComponent < ApplicationComponent
  attr_reader :work, :members_scope

  # @param work [Work]
  # @param members_scope [ActiveRecord::Relation] the work's members to show texts for, in order
  def initialize(work:, members_scope:)
    @work = work
    @members_scope = members_scope
  end

  def transcription_texts
    texts_by_accessor[:transcription]
  end

  def handwriting_transcription_texts
      texts_by_accessor.fetch(:handwriting_transcription, [])
  end

  def translation_texts
    texts_by_accessor[:english_translation]
  end

  private

  # Every kind of text the tabs might show, fetched in one query.
  def texts_by_accessor
    @texts_by_accessor ||= begin
      accessors = [:transcription, :english_translation]
      if ScihistDigicoll::Env.lookup(:gemini_htr_transcripts_feature_flag) &&
          work.handwriting_transcription_mode? &&
          work.handwriting_transcription_request.present? &&
          !work.suppress_handwriting_transcription_display
        accessors << :handwriting_transcription
      end
      Work::TextPage.compile(members_scope, accessors: accessors)
    end
  end
end
