class OralHistoryAiConversationController < ApplicationController
  # refresh is a JS fetch, but user already passed challenge on show before polling it
  # so challenge should never be triggered by appropriate use
  bot_challenge only: [:show, :refresh]

  def create
    # form isn't bot-challenged, so require turnstile here unless challenge already passed
    unless TurnstileFormProtection.for(self).passed?
      # store in flash for form to re-display entry, with error message
      flash[OralHistory::AiConversationFormComponent::FLASH_KEY] = {
        "q" => params[:q],
        "include_restricted" => params[:include_restricted],
        "error" => TurnstileFormProtection::FAILED_MESSAGE
      }
      redirect_to helpers.oral_histories_collection_path(anchor: "tab=ai-search-tab-pane&anchor=collection-header")
      return
    end

    # convert include_restricted to an access limit; empty access limit means searching everything.
    include_restricted = params["include_restricted"] == "1"
    session[OralHistory::AiConversationFormComponent::INCLUDE_RESTRICTED_SESSION_KEY] = include_restricted
    search_params = { "access_limit" => (include_restricted ? nil : 'immediate_or_automatic')}

    conversation = OralHistoryAiConversationJob.launch(session_id: session.id, question: params.require(:q), search_params: search_params)

    redirect_to oral_history_ai_conversation_path(conversation.external_id)
  end

  # See your question and possibly answer if it's complete!
  def show
    @conversation = OralHistory::AiConversation.find_by_external_id!(params.require(:id))
  end

  # hacky way to deliver partial HTML for our thing that should prob be
  # repalced by turbo-streams at some point
  def refresh
    conversation = OralHistory::AiConversation.find_by_external_id(params.require(:id))

    # only generate if there's been a change, and set last-modified header
    # We do manual etag so we can include same value in initial response too for comparison.
    if stale?(etag: conversation.cache_key_with_version)
      render OralHistory::AiConversationDisplayComponent.new(conversation), layout: false
    end
  end
end
