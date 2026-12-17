class OralHistoryAiConversationController < ApplicationController
  # refresh is a JS fetch, but user already passed challenge on show before polling it
  # so challenge should never be triggered by appropriate use
  bot_challenge only: [:show, :refresh]

  # empty question form
  def new
    # for now maybe we're not showing counts at all actually.
    #@immediate_or_automatic_count = OralHistory::CategoryWithChunksCount.new(category: :immediate_or_automatic).fetch_count
    #@all_count = OralHistory::CategoryWithChunksCount.new(category: :all).fetch_count
  end

  def create
    # form isn't bot-challenged, so require turnstile here unless challenge already passed
    unless turnstile_form_protection.passed?
      flash.now[:alert] = TurnstileFormProtection::FAILED_MESSAGE
      render :new
      return
    end

    # convert include_restricted to an access limit; empty access limit means searching everything.
    include_restricted = params["include_restricted"] == "1"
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

  private

  # one per request, for the form partial and the submit check
  def turnstile_form_protection
    @turnstile_form_protection ||= TurnstileFormProtection.new(
      token: params["cf-turnstile-response"],
      remote_ip: request.remote_ip,
      bot_challenge_passed: BotChallengePage::BotChallengePageController._bot_detect_passed_good?(self)
    )
  end
  helper_method :turnstile_form_protection
end
