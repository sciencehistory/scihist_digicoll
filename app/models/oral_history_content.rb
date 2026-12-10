# A sort of "sidecar" object with extra Work content for Oral Histories, especially
# related to OHMS.
#
# A work optionally has_one of these. There is a unique index to make sure there
# can indeed only be one.
#
# You can do `oral_history_content = work.oral_history_content!` to create
# the 'sidecar' if it doesn't already exist, else use the existing one.
#
# The sidecar has a shrine file slot for combined audio derivatives:
# combined_audio_m4a.
#
# To store a created derivative directly to 'store' storage, you can use some custom methods,
# passing a `File` object or other shrine-compatible io-like object.
#
#     oral_history_content.set_combined_audio_m4a!(io)
#
# There is a string field `combined_audio_fingerprint` for fingerprinting
# combined files for staleness, and a JSONB field combined_audio_component_metadata
# expected to hold a hash of metadata on components of combined audio.
#
# There is a text/blob slot for the OHMS XML file, `ohms_xml_text`. It's not
# a shrine file attachment, just a postgres `text` column. At #ohms_xml is an
# object that provides access to elements from the parsed XML.
#
# ## Auto-indexing
#
# Saving an OralHistoryContent object with changes to transcript text will by default
# automatically cause solr reindex of associated work.
#
# Note this means if you are making large scale changes to OralHistoryContent objects,
# there are no performance concerns, as the naive approach might issue an individual
# SQL query for the work associated with each OralHistoryContent... and then issue
# a separate non-batched solr update for each. The solution is eager-loading
# associated works, and using kithe techniques to control auto-indexing: batch-updating,
# or turning off auto-updating.
#
class OralHistoryContent < ApplicationRecord
  include AttrJson::Record
  include AttrJson::NestedAttributes
  self.table_name = "oral_history_content"

  belongs_to :work, inverse_of: :oral_history_content

  has_and_belongs_to_many :interviewer_profiles
  has_and_belongs_to_many :interviewee_biographies

  # Delete all embedding chunks if we get deleted, should be fine `delete` instead of `destroy`,
  # we don't need callbacks?
  has_many :oral_history_chunks, -> { order(start_paragraph_number: :asc, end_paragraph_number: :asc) }, inverse_of: :oral_history_content, dependent: :delete_all

  after_save :delete_chunks_on_transcript_change

  include CombinedAudioUploader::Attachment.new(:combined_audio_m4a)

  after_update_commit :ensure_combined_audio_after_change

  # Generic attachment with with no custom uploader behavior at all
  include GenericActiveRecordUploader::Attachment.new(:input_docx_transcript)
  include GenericActiveRecordUploader::Attachment.new(:output_sequenced_docx_transcript)

  # an array of OralHistoryCotent::Paragraphs extracted from PDF, with source.provenance
  # metadata to tell freshness.
  attr_json :extracted_paragraph_container, OralHistoryContent::ParagraphContainer.to_type

  enum :combined_audio_derivatives_job_status,  {
    queued:    'queued',
    started:   'started',
    failed:    'failed',
    succeeded: 'succeeded'
  }

  # omit really long ones from inspect
  self.filter_attributes = [:json_attributes, :extracted_paragraph_container]

  # Different availability modes for OH, including some where non-published assets are
  # still requestable. The first two are going to be altered in the future
  #
  #   * direct: "Normal" mode, published assets are directly available to the public with
  #     a click, non-published assets are simply not. Displays as "Public"
  #
  #   * automatic_request: Displays as "Registered Patrons", any registered patrons can see.
  #     Formerly: after filling out request form, user gets access to designated non-public
  #     assets without human intervention. Which is why the name.
  #
  #   * reviewed_request: after filling out request form, request needs to be approved by human
  #
  #   * embargoed: Signal that non-published assets should be strictly controlled and not available
  #     for AI features etc. We need this at Work level for performance and clarity reasons,
  #     not to have to examine individual assets and guess intent.
  #     Assets should still be non-published for safety.
  #
  # For request modes enabled at the work level, individual assets also need their oh_available_by_request flag
  # set, to be extra sure this non-published asset is meant to be available by request.
  #
  # backed by a pg enum. methods such as `availability_direct?` or `availabiltiy_reviewed_request?`
  # are available, along with scopes like `OralHistoryContent.availability_embargoed`
  #
  enum :availability_mode,
    {direct: 'direct', automatic_request: 'automatic_request', reviewed_request: 'reviewed_request', embargoed: 'embargoed'},
    prefix: "availability"

  def available_by_request?
    availability_automatic_request? || availability_reviewed_request?
  end

  # If an OH is fully public, we store it's derivatives in a public cacheable S3 bucket,
  # but if it's by-request only we need to store it in a private bucket and deliver temporary URLs.
  def combined_audio_store_key
    availability_direct? ? :combined_audio_derivatives : :restricted_combined_audio_derivatives
  end

  # Has a file, and stored fingerprint matches current available audio. Fetches work members.
  def combined_audio_up_to_date?
    combined_audio_m4a.present? &&
      combined_audio_fingerprint == CombinedAudioDerivativeCreator.new(work).fingerprint
  end

  # embargoed OHs should have no combined audio at all
  def combined_audio_in_correct_storage?
    combined_audio_m4a.nil? ||
      (!availability_embargoed? && combined_audio_m4a.storage_key.to_sym == combined_audio_store_key)
  end

  # Up to date and in correct storage. Fetches work members.
  def combined_audio_good?
    combined_audio_in_correct_storage? && combined_audio_up_to_date?
  end

  # shrine deletes the old file on save
  def remove_combined_audio!
    self.combined_audio_m4a = nil
    self.combined_audio_fingerprint = nil
    self.combined_audio_component_metadata = nil
    save!
  end

  # scopes for finding certain kinds of OH's. We add ".distinct" to them all to make them all composable,
  # even though really only needed for available_immediate, does not hurt.

  # note that rails enum for `availability_mode` above gives us scopes for
  # availability_direct availability_automatic_request, availability_reviewed_request
  # availability_embargoed

  # We'll provide this for convenience?
  scope :all_except_fully_embargoed, -> {
    where(availability_mode: ["direct", "automatic_request", "reviewed_request"])
  }

  scope :direct_or_automatic, -> {
    where(availability_mode: ["direct", "automatic_request"])
  }

  after_commit :after_commit_update_work_index_if_needed

  # Sets IO to be combined_audio_m4a, writing directly to "store" storage,
  # and *saves model*.
  def set_combined_audio_m4a!(io)
    set_combined_audio!(combined_audio_m4a_attacher, io, mime_type: "audio/mp4", file_suffix: "m4a")
  end


  # A OralHistoryContent::OhmsXml object that provides access to parts of XML we need.
  #
  # Note that this is cached with whatever content is loaded, if ohmx_xml_text changes,
  # it'll be wrong. That doesn't really happen, we don't access this again right
  # after setting ohms_xml_text before a page reload.
  def ohms_xml
    return nil unless ohms_xml_text.present?
    @ohms_xml ||= OhmsXml.new(ohms_xml_text)
  end

  def has_ohms_transcript?
    return @has_ohms_transcript if defined?(@has_ohms_transcript)

    @has_ohms_transcript = begin
      transcript_text = ohms_xml&.transcript_text
      # OHMS sometimes gives you a transcript body that says "No transcript.", argh!
      transcript_text.present? && transcript_text != "No transcript."
    end
  end

  def has_ohms_index?
    @has_ohms_index ||= ohms_xml&.index_points&.present?
  end

  # OHMS transcript or index, or PDF-extracted transcript with timestamps
  def has_synchronized_transcript?
    has_ohms_transcript? || has_ohms_index? || !!extracted_paragraph_container&.has_timestamps?
  end

  def combined_audio_derivatives_job_status=(value)
    super
    self.combined_audio_derivatives_job_status_changed_at = DateTime.now
  end

  private

  # Kind of hacky way to trigger reindex of work when transcripts are changed here,
  # since we now index transcripts in solr. Called in after_commit hook.
  #
  # If the last save changed the transcript, and we HAVE a work, and kithe configuration
  # is currently set up to auto-index that work... autoindex it.
  #
  # Note this means if you are making large scale changes to OralHistoryContent objects,
  # there are no performance concerns, as the naive appraoch might issue an individual
  # SQL query for the work associated with each OralHistoryContent... and then issue
  # a separate non-batched solr update for each. The solution is eager-loading
  # associated works, and using kithe techniques to control auto-indexing: batch-updating,
  # or turning off auto-updating.
  def after_commit_update_work_index_if_needed
    return unless (
      (self.saved_changes.keys & ["ohms_xml_text", "searchable_transcript_source", "extracted_paragraph_container", "availability_mode"]).present?
    )
    return unless work && Kithe::Indexable.auto_callbacks?(work)

    work.update_index
  end

  # Sets IO to given shrine attacher, writing directly to "store" storage,
  # and *saves model*.
  #
  # Trying to skip the two-stage two-copy shrine attachment process ("promotion"),
  # when the file is app backend-created, and doens't need it. But is this a mistake,
  # should we just use standard approach? This one requires *saving* the model to make
  # sure we avoid orphaned file in store.
  def set_combined_audio!(shrine_attacher, io, mime_type:, file_suffix:)
    original = shrine_attacher.get
    metadata = { "mime_type" => mime_type, "filename" => "combined.#{file_suffix}" }
    shrine_attacher.attach(io, metadata: metadata)
    self.save!
  rescue StandardError => e
    shrine_attacher.set(original)
    self.combined_audio_derivatives_job_status = "failed"
    self.save!
    raise e
  end

  # mode change can change storage location and which audio is available
  def ensure_combined_audio_after_change
    if saved_change_to_availability_mode?
      EnsureCombinedAudioDerivativeJob.perform_later(work)
    end
  end

  def delete_chunks_on_transcript_change
    # if our transcript has changed, our chunks and embeddings are likely no longer valid, delete them.
    if saved_change_to_ohms_xml_text?
      # use delete without callbacks, it's okay and more efficient
      oral_history_chunks.delete_all
    end
  end
end
