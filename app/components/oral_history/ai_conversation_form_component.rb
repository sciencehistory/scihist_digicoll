module OralHistory
  # AI question form with tips and beta notice, usable from any controller.
  class AiConversationFormComponent < ApplicationComponent
    attr_reader :q, :include_restricted

    def initialize(q: nil, include_restricted: true)
      @q = q
      @include_restricted = include_restricted
    end
  end
end
