class Work

  # A little value class for a piece of text and an index numer/label --
  # the things we need to display an individual
  # asset-page's worth of transcription or translation text
  class TextPage
    attr_reader :friendlier_id, :image_number, :text

    # Plucks just the friendlier_id and texts of each member, straight from the database,
    # in a single query for all the kinds of text asked for, so it works for any number of
    # members without loading them as models.
    #
    # Members are numbered in order, we have nothing better to call them at present
    # than "Image 1", 'Image 2" etc  -- but maybe can do something more sophisticated later?
    # Child works are counted in the numbering, but never have text.
    #
    # @param members_scope [ActiveRecord::Relation] ordered members of a work, perhaps
    #   already filtered to just the public ones or whatever.
    #
    # @param accessors [Array<Symbol>] Asset attr_json attributes: generally `:transcription`,
    #    `:handwriting_transcription` and/or `:english_translation`.
    #
    # @return [Hash{Symbol => Array<TextPage>}] for each accessor, the pages that have that
    #   text, in order; empty if none do.
    def self.compile(members_scope, accessors:)
      # SQL for the columns we want to pluck
      text_columns = accessors.collect do |accessor|
        attr_def = Asset.attr_json_registry.fetch(accessor)
        Arel.sql("#{Asset.connection.quote_column_name(attr_def.container_attribute)} ->> #{Asset.connection.quote(attr_def.store_key)}")
      end

      # A scope with `includes` turns pluck into an eager-loading join, which would make
      # our columns ambiguous, so remove it.
      rows = members_scope.except(:includes).pluck(:friendlier_id, *text_columns)

      accessors.each_with_index.to_h do |accessor, column_index|
        pages = rows.each_with_index.filter_map do |(friendlier_id, *texts), i|
          text = texts[column_index]
          TextPage.new(friendlier_id: friendlier_id, image_number: i+1, text: text) if text.present?
        end
        [accessor, pages]
      end
    end

    def initialize(friendlier_id:, image_number:, text:)
      @friendlier_id = friendlier_id
      @image_number = image_number
      @text = text
    end

    def page_label
      "Image #{image_number}"
    end
  end
end
