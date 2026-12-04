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

  # If false, there's nothing to put in the tabs, so no need to render this at all.
  def any_texts?
    transcription_texts.present? || handwriting_transcription_texts.present? || translation_texts.present?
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


  # We always want to show transcription and translation texts.
  # Handwriting transcripts, though, are only fetched if:
  #    the feature flag is turned on
  #    this work is in handwriting transcription mode
  #    the work has an existing handwriting transcription request present
  #    a user has not suppressed the display of the handwriting transcription.
  def fetch_handwriting_transcription_texts?
    ScihistDigicoll::Env.lookup(:gemini_htr_transcripts_feature_flag) &&
      work.handwriting_transcription_mode? &&
      work.handwriting_transcription_request.present? &&
      !work.suppress_handwriting_transcription_display
  end

  # Every kind of text the tabs might show, fetched in one query.
  def texts_by_accessor
    @texts_by_accessor ||= begin
      accessors = [:transcription, :english_translation]
      accessors << :handwriting_transcription if fetch_handwriting_transcription_texts?
      Work::TextPage.compile(members_scope, accessors: accessors)
    end
  end
end
