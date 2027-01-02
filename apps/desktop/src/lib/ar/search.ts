export const search = {
  placeholder: "Session, project, action or words from a conversation",
  heading: "In conversations",
  searching: "Searching conversations",
  none: "No conversation contains these words",
  partial: "The oldest ones weren’t read",
  unnamed: "Untitled conversation",
  unknownDate: "date unavailable",
  unknownProject: "folder unavailable",
  opening: "Reopening the conversation",
  you: "You",
  agent: "Agent",
};

export const searchFailures = {
  query_too_short: {
    what: "The search is too short",
    fix: "Type at least three characters.",
  },
  query_too_long: {
    what: "The search is too long",
    fix: "Keep a few words, two hundred characters at most.",
  },
  conversation_not_found: {
    what: "This conversation is no longer on the server",
    fix: "Its log was deleted. Run the search again.",
  },
  folder_missing: {
    what: "This conversation’s folder no longer exists",
    fix: "It can’t be reopened without it.",
  },
};
