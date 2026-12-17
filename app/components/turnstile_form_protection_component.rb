# Turnstile widget placeholder, rendered client-side by turnstile_form_protection.js.
#
# Render on its own just above the form's buttons; usually invisible, see JS.
class TurnstileFormProtectionComponent < ApplicationComponent
  def render?
    protection.needed?
  end

  def protection
    @protection ||= TurnstileFormProtection.for(controller)
  end
end
