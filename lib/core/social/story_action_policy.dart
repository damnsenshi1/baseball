enum StoryMenuAction {
  muteAudio,
  viewers,
  addToHighlight,
  archive,
  deleteOwn,
  hideUserStories,
  report,
}

const ownerStoryMenuActions = <StoryMenuAction>{
  StoryMenuAction.muteAudio,
  StoryMenuAction.viewers,
  StoryMenuAction.addToHighlight,
  StoryMenuAction.archive,
  StoryMenuAction.deleteOwn,
};

const viewerStoryMenuActions = <StoryMenuAction>{
  StoryMenuAction.muteAudio,
  StoryMenuAction.hideUserStories,
  StoryMenuAction.report,
};

Set<StoryMenuAction> storyMenuActions({required bool isOwner}) =>
    isOwner ? ownerStoryMenuActions : viewerStoryMenuActions;

bool get ownerStoryMenuPolicySafe =>
    !ownerStoryMenuActions.contains(StoryMenuAction.hideUserStories) &&
    !ownerStoryMenuActions.contains(StoryMenuAction.report);
