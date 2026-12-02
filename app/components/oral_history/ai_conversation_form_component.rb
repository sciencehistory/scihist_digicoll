module OralHistory
  # AI question form with tips and beta notice. Restores values and error from flash after a failed submit.
  class AiConversationFormComponent < ApplicationComponent
    # flash key controller sets on failed submit, hash with "q", "include_restricted", "error"
    FLASH_KEY = :ai_conversation_form

    # remembers last submitted include_restricted choice as form default
    INCLUDE_RESTRICTED_SESSION_KEY = :oh_ai_include_restricted

    def q
      flash_values["q"]
    end

    # flash from failed submit, else remember last submitted choice, else true
    def include_restricted
      return flash_values["include_restricted"] == "1" if flash_values.key?("include_restricted")

      helpers.session.fetch(INCLUDE_RESTRICTED_SESSION_KEY, true)
    end

    def error
      flash_values["error"]
    end

    private

    def flash_values
      @flash_values ||= helpers.flash[FLASH_KEY] || {}
    end
  end
end
