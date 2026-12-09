#
# Suggest AI oral history search on search results when we decide it's approrpiate
#
# Component is only conditionally displayed when we decide it's an appropriate suggestion.
#
class AiSearchSuggestComponent < ApplicationComponent
  OH_SHARE_THRESHOLD = 0.36
  OH_DEPARTMENT = CollectionShowController::ORAL_HISTORY_DEPARTMENT_VALUE

  delegate :oral_histories_collection_path, to: :helpers

  # @param search_state [Blacklight::SearchState] optional, defaults to the controller's search_state, raises ArgumentError if neither is available
  # @param solr_response [Blacklight::Solr::Response] optional, search results response used for facet counts,
  #   defaults to the controller's @response, raises ArgumentError if neither is available
  def initialize(search_state: nil, solr_response: nil)
    @search_state = search_state
    @solr_response = solr_response
  end

  DISMISS_COOKIE = "hide_ai_search_suggest"

  def render?
    # if they dismissed this suggestion, we remember for 4 days and don't show again
    return false if controller.request.cookies[DISMISS_COOKIE].present?

    search_limited_to_oral_histories? || (mostly_oral_histories_in_results? && oral_history_on_page?)
  end

  # lazy, helpers only available once rendering starts. (controller.search_state is private)
  def search_state
    @search_state ||= (helpers.search_state if helpers.respond_to?(:search_state)) ||
      raise(ArgumentError, "Couldn't find search_state on the controller, must pass in search_state:")
  end

  # lazy, controller only available once rendering starts. (Blacklight has no response accessor)
  def solr_response
    @solr_response ||= controller.view_assigns["response"] ||
      raise(ArgumentError, "Couldn't find @response on the controller, must pass in solr_response:")
  end

  def search_limited_to_oral_histories?
    genre_facet_includes_oral_histories? || dept_facet_includes_oral_histories? || searching_within_an_oral_history_collection?
  end

  def genre_facet_includes_oral_histories?
    search_state.filter("genre_facet").values.any? { |v| v.match?(/\Aoral histor/i) }
  end

  def dept_facet_includes_oral_histories?
    search_state.filter("department_facet").values.any? { |v| v.match?(/oral histor/i) }
  end

  def searching_within_an_oral_history_collection?
    return false unless controller.is_a?(CollectionShowController)

    collection = helpers.collection
    collection.friendlier_id == ScihistDigicoll::Env.lookup(:oral_history_collection_id) ||
      collection.department == OH_DEPARTMENT
  end

  # Use Department rather than Genre facet counts: facet responses are truncated to the top 6 values,
  # and there are fewer than 6 departments, so all are included.
  def mostly_oral_histories_in_results?
    return false if solr_response.total.zero?

    item = solr_response.aggregations["department_facet"]&.items&.find do |i|
      i.value == OH_DEPARTMENT
    end

    (item&.hits || 0).to_f / solr_response.total > OH_SHARE_THRESHOLD
  end

  # Models are bulk-loaded onto solr documents by kithe (SearchServiceBulkLoad), so no extra queries.
  def oral_history_on_page?
    solr_response.documents.any? { |doc| doc.model.try(:department) == OH_DEPARTMENT }
  end
end
