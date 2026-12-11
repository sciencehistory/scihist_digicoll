// Remember dismissal of AiSearchSuggestComponent alert for 4 days; component checks cookie server-side.
document.addEventListener("close.bs.alert", (event) => {
  if (event.target.matches("[data-ai-search-suggest-alert]")) {
    document.cookie = `hide_ai_search_suggest=1; max-age=${4 * 24 * 60 * 60}; path=/; SameSite=Lax`;
  }
});
