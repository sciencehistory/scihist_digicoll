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
    @transcription_texts ||= Work::TextPage.compile(members_scope, accessor: :transcription)
  end

  # Empty unless the gemini_htr_transcripts_feature_flag is on, so the AI Transcription
  # tab isn't shown to the public until we're ready; and empty if staff have hidden
  # this work's transcription.
  # tab isn't shown to the public until we're ready.
  #
  # Also empty unless the work is in handwriting transcription mode and has a request on
  # record, whatever its status, so we don't query for transcripts most works can't have.

#   def handwriting_transcription_texts
#     @handwriting_transcription_texts ||= if ScihistDigicoll::Env.lookup(:gemini_htr_transcripts_feature_flag) &&
#         work.handwriting_transcription_mode? &&
#         work.handwriting_transcription_request.present?
# >>>>>>> dd0b093 (Only look for AI transcripts on works with a handwriting transcription request)

  def handwriting_transcription_texts
    @handwriting_transcription_texts ||= if ScihistDigicoll::Env.lookup(:gemini_htr_transcripts_feature_flag) &&
                                            work.handwriting_transcription_mode? &&
                                            work.handwriting_transcription_request.present? &&
                                            !work.suppress_handwriting_transcription_display
      Work::TextPage.compile(members_scope, accessor: :handwriting_transcription)
    else
      []
    end
  end

  def translation_texts
    @translation_texts ||= Work::TextPage.compile(members_scope, accessor: :english_translation)
  end
end
