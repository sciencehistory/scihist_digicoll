module OralHistory
  # AI question form with tips and beta notice. Restores values and error from flash after a failed submit.
  class AiConversationFormComponent < ApplicationComponent
    # flash key controller sets on failed submit, hash with "q", "include_restricted", "error"
    FLASH_KEY = :ai_conversation_form

    def q
      flash_values["q"]
    end

    def include_restricted
      flash_values.fetch("include_restricted", "1") == "1"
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
