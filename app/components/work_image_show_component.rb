# frozen_string_literal: true

# The standard image-centered work show page, used for works by default, when
# we don't have a special purpose work show page.

# We will only show `members_per_batch` number of thumbnails in initial load.
# The template will also include an invisible span giving the JS code on the front end
# the start index at which to start retrieving more thumbnails.

class WorkImageShowComponent < ApplicationComponent
  delegate :construct_page_title, :current_user, to: :helpers

  attr_reader :work, :work_download_options, :members_per_batch

  DEFAULT_MEMBERS_PER_BATCH = 50

  def initialize(work, members_per_batch: DEFAULT_MEMBERS_PER_BATCH)
    @work = work
    @members_per_batch = members_per_batch

    # work download options are expensive, so we calculate them here so we can use them
    # in several places
    @work_download_options = WorkDownloadOptionsCreator.new(work).options
  end

  def ordered_viewable_members_scope
    @ordered_viewable_members_scope ||= @work.ordered_viewable_members_excluding_pdf_source(current_user: current_user)
  end

  def limited_ordered_viewable_members
    @limited_ordered_viewable_members ||= ordered_viewable_members_scope.limit(members_per_batch).strict_loading.to_a
  end

  def more_pages_to_load?
    total_count > members_per_batch
  end

  def total_count
    @total_count ||= ordered_viewable_members_scope.count
  end

  # Zero-based start index for next batch of thumbnails, if needed.
  def start_index
    members_per_batch
  end

  # Public members, ordered, to be displayed as thumbnails
  # underneath the hero/representative image -- excluding the hero if it's the
  # first item in ordered list, cause it looks messy to show it twice in a row,
  # especially when we only have 2 or especially one member!
  #
  # We need to provide accessible labels to actions for images in list,
  # and the best we can do is "Image 1", "Image 2", "Image 10" etc.
  #
  # What that label is depends on if we excluded the representative or not though.
  # So we return MemberForThumbnailDisplay objects that have both the "member"
  # (Work or Asset), AND it's accessible label eg "Image 5"
  #
  def member_list_for_display
    @member_list_display ||= begin
      members = limited_ordered_viewable_members
      # If the representative image is the first item in the list, don't show it twice.
      start_image_number = 1
      if members[0] == representative_member
        members.delete_at(0)
        start_image_number = 2
      end

      members.collect.with_index do |member, index|
        MemberForThumbnailDisplay.new(member: member, image_label: "Image #{start_image_number + index}")
      end
    end
  end

  def members_for_transcription_tabs
    # We never have this state, so didn't write code to handle it. Currently we don't
    # have any bredig-transcription-type works with more than 8 pages. If we do exceed
    # batch size, have to figure out how to get what we need to transcripton tabs, perhaps
    # change UX.
    if has_transcription_or_translation? && total_count > members_per_batch
      raise "We were not expecting and can not currently handle a Work that needs transcription tabs and has more than #{members_per_batch} members. This one (#{work.friendlier_id}) has #{total_count}"
    end

    limited_ordered_viewable_members
  end

  def has_transcription_or_translation?
    # at least one 'english_translation' or 'transcription' -- or, if the
    # gemini_htr_transcripts_feature_flag is on and staff haven't hidden it, 'handwriting_transcription' --
    # that is not NULL and not empty string
    conditions = [
      "NULLIF(json_attributes ->> 'english_translation', '') is not null",
      "NULLIF(json_attributes ->> 'transcription', '') is not null"
    ]
    if ScihistDigicoll::Env.lookup(:gemini_htr_transcripts_feature_flag) && !work.suppress_handwriting_transcription_display
      conditions << "NULLIF(derived_metadata_jsonb ->> 'handwriting_transcription', '') is not null"
    end

    @has_transcription_or_translation ||= ordered_viewable_members_scope.
      where(conditions.join(" OR ")).
      exists?
  end


  # We don't want the leaf_representative, we want the direct representative member
  # to pass to MemberImageComponent. This will be an additional SQL fetch to
  # member_list_for_display, but a small targetted one-result one.
  def representative_member
    # memoize with a value that could be nil....
    return @representative_member if defined?(@representative_member)

    @representative_member = (work.representative.try(:role) != PdfToPageImages::SOURCE_PDF_ROLE) ?  work.representative : nil
  end

  # A weird helper method to lset us conditionally sometimes wrap
  # the work description in TranslationTabsComponent, other times not.
  #
  #   <%= maybe_wrap_with_component(wrapping_component: WrappingComponent.new, should_wrap: boolean) do %>
  #      More content that may or may not be wrapped.
  #   <% end %>
  def maybe_wrap_with_component(wrapping_component:, should_wrap:)
    if should_wrap
      render wrapping_component do
        yield
      end
    else
      yield
    end
  end

  # Encapsulates a member (Asset or Work), and an `image_label` like
  # "Image 5" that we use as a "best we've got" accessible label for
  # acitons like "Download Image 5"
  class MemberForThumbnailDisplay
    attr_reader :member, :image_label

    def initialize(member:, image_label:)
      @member = member
      @image_label = image_label
    end
  end
end
