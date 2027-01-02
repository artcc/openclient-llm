---
description: "Use when changing OpenClient SwiftUI visuals, interaction feedback, accessibility, localization, or visible UI states."
---

# OpenClient UI Design

## Contract

- These rules define OpenClient's stable visual and interaction constraints. UI changes must follow them or update this
  specification deliberately in the same change.
- Use the surrounding feature code for concrete details not specified here, such as exact icons, copy, spacing, navigation,
  and animation values. Those details do not override this contract.
- Do not use this specification as a reason to redesign unrelated UI.
- Follow [Layering](architecture.instructions.md#layering). Render presentation state and send user actions and
  lifecycle events to the ViewModel. Pass values and UI event callbacks to subviews. Keep business services out of
  view initializers, SwiftUI environments and bindings.
- Keep native presentation in the View. For example, when integrating StoreKit's `requestReview`, let SwiftUI
  present in the active window on a ViewModel signal. Assign eligibility, timing and limits to a UseCase.
- Accessibility, motion, preview, and state-presentation rules apply to new or materially changed surfaces; they do not
  require unrelated retrofits of untouched views.

## Native Visual Language

- Prefer native SwiftUI controls, containers, materials, interactions, and platform conventions over custom replicas.
- Use Liquid Glass where the current hierarchy calls for a distinct surface or interactive control.
- Do not add glass to navigation, toolbar, tab, sidebar, or other system chrome that already supplies it.
- Avoid nested or overlapping glass surfaces that create double glass. Group related glass elements only when their
  composition requires it.
- Apply interactive glass only to interactive elements; preserve legibility over changing backgrounds and appearances.
- Use semantic system colors and semantic asset colors. Do not hardcode RGB or hexadecimal colors in views.
- In Settings > Appearance, sort Theme, the platform setting (App Icon on iOS and iPadOS, Show in Menu Bar on
  macOS) and the message color controls by localized title. Sort the color group by Message Bubble Color.
  Keep the bubble picker, optional custom color, text picker, live preview and any contrast warning together
  in that order, with separators only between groups. On iOS and iPadOS, use native labels for App Icon,
  Theme and the color menus so their titles and symbols align with other Settings rows. Scale the App Icon
  thumbnail with Dynamic Type.
- Follow the system appearance by default. Theme offers System, Light, and Dark on iOS, iPadOS, and macOS.
  The Theme icon reflects the selected preference, even when System follows a change in device appearance.
  Apply the selection immediately throughout the app, including the macOS menu bar chat. Store it per installation
  and restore System on Reset App Data.
- Message Bubble Color offers Blue (default), Purple, Green, Orange, Gray and Custom, a native opaque color picker
  for Custom, and a live sample using the chat's user message style. Presets adapt to appearance. Message Text Color
  offers Automatic (default), White or Black. Sort both color menus by localized title, keeping Custom last in
  every language. Show a nonblocking warning below the preview when contrast in the current appearance falls
  below 4.5:1. Preserve the text choice
  when changing backgrounds. Store both choices and the last custom sRGB color per installation, apply them
  immediately in all chats including the macOS menu bar, and restore defaults on Reset App Data.

## Typography And Symbols

- Use semantic system text styles for the interface by default.
- Keep Poppins as a selective display accent where OpenClient already establishes it; do not turn it into the default UI
  typeface.
- Ensure custom typography scales relative to a Dynamic Type text style and does not clip at accessibility sizes.
- Prefer SF Symbols for generic actions, status, and concepts. Preserve custom artwork for OpenClient and provider branding.
- Use `AppLogoImage` for static OpenClient branding across the apps, including the privacy cover and the final launch
  still. The selected Home Screen icon appears in-app only in the Settings icon row and picker on iOS and iPadOS.
- In the iPad tab sidebar, place the logo and Poppins SemiBold OpenClient name above the search field. Stack them
  when they cannot fit side by side.
- In regular-width iPad windows with tabs at the top, use 32 pt horizontal margins for history, search results,
  Models and Settings. Keep native navigation titles. With the sidebar visible, retain the 900 pt maximum for
  history and search results. Let Models and Settings fill the detail column with matching native margins.
  Keep chat messages and the composer aligned in their own centered 800 pt maximum reading column.
- Show in Menu Bar defaults to on, is stored per installation, and resets to on with Reset App Data. Apply changes
  immediately. When off, close the popover and remove the button. When on, show the button only with a configured
  server or a ready on-device model.
  Use the 18 pt monochrome `MenuBarLogo` vector template so AppKit controls its tint.
  Keep the button's accessibility label as “OpenClient”.

## Modal Sheets

- Use the same presentation for the same task wherever it opens. For standard sheets with Done, reuse `AppSheet`
  from `Shared/Core/Views`. It owns the `NavigationStack`, title, toolbar, sizing and dismissal. Present it directly
  from `.sheet` without a second navigation stack, custom header, divider or competing frame at the call site.
- On iPhone, use system sheet sizing, an inline navigation title and native toolbar actions. Keep the content
  scrollable when the keyboard or Dynamic Type reduces the available space.
- On iPad, use the same navigation and actions as on iPhone. Let the system adapt the sheet to the available
  window width, including multitasking. Preserve the current selection and draft across size changes.
- On Mac, use 700 × 500 points for app-owned Settings sheets and the same views opened elsewhere. Use the native
  navigation title and toolbar. Fill the space below the title even during loading, empty and error states.
  Keep the title and actions visible while the content scrolls.
- Use Done in `.confirmationAction` for informational sheets and screens where changes take effect immediately.
  Place Refresh, Add or Reset in `.sheetAction` (`.automatic` on macOS, `.topBarLeading` on iOS and iPadOS).
  Verify that both actions are visible and usable in a presented sheet, including with an empty list. macOS can
  omit `.primaryAction` alongside `.confirmationAction`. Keep refresh progress in place. Reserve `.cancellationAction`
  for cancellation. On macOS, Escape dismisses without applying a draft when a focused control does not handle it.
  Block Done, Escape and interactive dismissal while the Tip Jar is processing a purchase or restore.
- For draft editors, use native Cancel and Save or Done actions in `.cancellationAction` and `.confirmationAction`.
  Disable confirmation for invalid input. Only explicit confirmation applies edits. Keep the Model Parameters
  editor's Reset and Done behavior described below.
- In Personal Context, refresh the form on external profile changes only while it has no unsaved edits.
  Preserve the entire draft during editing. While saving, block edits and dismissal. Dismiss on success; on failure, keep
  the draft visible with a localized error and allow an explicit retry.
- For a detail pushed within a sheet, use native Back and keep search and filters on the list. When a separate
  sheet is needed, present it from the current sheet and dismiss only that level. Follow `skills.instructions.md`
  for skill preview navigation and preserve the parent state when returning.
- Leave system dialogs, pickers and SDK-owned presentations such as Votice under their respective owners.

## Interaction

- Keep new or changed motion restrained, interruptible, and tied to meaningful state changes. Respect Reduce Motion when
  adding repeating, spatial, or decorative animation, and avoid animation that destabilizes live content.
- Preserve native keyboard, pointer, focus, context-menu, and touch behavior for each platform.
- Keep interactive targets reachable and clearly labelled when their visible content does not communicate the action.
- Confirm destructive operations that can remove user data or cannot be undone. Use the platform-native destructive role
  and retain a clear cancellation path.

## Accessibility And Localization

- Use English source strings. For the project's `Localizable.xcstrings`, translate new or changed entries, including
  accessibility labels, in the same change. Use the project's `knownRegions` excluding `Base`, including English.
- Let Xcode extract keys into `Localizable.xcstrings`. Use localization tooling or a scoped, structured catalog
  update to populate translations. Preserve unrelated entries, comments, substitutions, plural forms and formatting.
  Reuse existing translations when they fit the context.
- Check that each affected key has nonempty, translated values in all supported languages, with matching format
  arguments and appropriate plural forms. Compile the catalog and review the diff. Report any gaps explicitly.
- Write ellipses as three ASCII periods (`...`), never as `…` (U+2026), in app-authored UI strings, including
  localization keys and translations in `Localizable.xcstrings`. Keep Swift literals and catalog keys identical.
- Use localized SwiftUI literals, `String(localized:)`, or `LocalizedStringResource` according to the receiving API. Keep
  user, model, server, tag, and filename data verbatim. Permission prompts are maintained in localized
  `InfoPlist.strings`.
- Support VoiceOver with meaningful labels, values, hints when needed, logical reading order, and no interaction available
  only through visual position, color, hover, or gesture.
- Preserve sufficient contrast, Dynamic Type reflow, text selection where expected, and platform-appropriate target sizes.
- Do not encode meaning solely through color or animation.

## Launch Presentation

- During launch loading, play the silent, transparent blue OpenClient logo once on iOS, iPadOS, and macOS, regardless
  of the selected app icon. Use an ice-white or midnight-blue background following the app's effective appearance.
  Expand a soft blue and cyan glow behind the logo as the antenna lights up. Fade in the Poppins SemiBold wordmark with a subtle
  rise that settles as the robot winks. With Reduce Motion, show the final still, steady glow, and wordmark immediately.
  Start playback only during launch.
- Keep other apps' audio playing during launch. On iOS and iPadOS, configure `.ambient` before creating the player.
  Show the final still if another feature has configured a different nondefault category or configuration fails.
- Use the existing loading interval. Never wait for playback to advance launch. Show a still and a small progress
  indicator if loading continues beyond the animation. Fade into destinations other than welcome over 200 ms.
- On first run, keep the same logo, wordmark, and glow mounted as they rise into the welcome layout. Reveal the
  introduction, benefits, and actions progressively. With Reduce Motion, present the layout immediately. Returning
  from server configuration shows the final still without replaying the animation.
- Welcome offers server setup and one secondary action to set up later. Keep the progress indicator off welcome;
  count only server configuration and confirmation as steps 1 and 2, including for VoiceOver.
- On macOS, present both setup steps in a centered, content-sized card over the adaptive launch background and glow.
  Keep navigation and footer actions visible while the body scrolls when space is limited.

## Launch Announcements

- In `MACOS_DMG` builds, show only update prompts from `app_update.macos_dmg`, never a banner or What's New.
  Global maintenance still takes priority over updates. Omit automatic App Store review requests and the
  Settings rating action in this distribution.
- Keep the banner in its existing Home inset with independent close and action targets. Reflow the text action below
  the copy when it cannot fit beside it; support Dynamic Type and narrow windows.
- What's New is a nonmodal floating card over the Home history for selected installed releases, not a first-install or
  required-update screen. Center it in the Home window on iPad and macOS, including the sidebar in the alignment. On iPhone,
  anchor it above the tab bar in compact layouts or at the bottom trailing edge of the detail area in wider layouts.
  Dim the entire Home window behind the card with translucent black, including safe areas. Leave
  surrounding navigation interactive; never follow the user into a chat. Fit the card to its
  contents with a 400-point maximum width, scroll notes only when needed, and keep the footer accessible. Use a fade
  instead of spatial motion with Reduce Motion. Present when no update or external entry takes priority. Offer a
  prominent Continue button and at most one secondary localized contextual action. Both dismissal and action acknowledge
  the ID; opening the App Store does not mean a review was submitted. Never automatically request a rating in a process
  that presented What's New.
- Show at most one kind of announcement per app process, including across windows. After What's New closes, leave the
  banner eligible for a later launch without recording a banner dismissal.

## Automatic App Store Reviews

- Request only on return to visible history from a non-private chat whose latest turn in that visit completed
  with a saved, nonempty reply. Discard the opportunity on a new attempt, navigation away or user interaction.
  Wait 1.5 seconds in active history; cancel on inactivity and recheck eligibility before calling StoreKit.
- Require 10 successful replies across at least 3 distinct local days. Allow at most one request per process and
  marketing version, at least 120 days apart. Count calls to StoreKit, which controls actual display. Keep the
  manual rating link independent of these limits.
- Count a completed local reply once when saved, including a successful retry or a save that finishes after
  navigation. Late saves must not restore an invalidated visit. Keep pending requests and input cancellation
  scoped to the originating window; all windows share usage and request limits.
- Start from zero without scanning existing chats. Store only response and day counts, the last active day and
  the last request date and version in local defaults. Clear them on Reset App Data. Exclude Private Chat and DMG.

## Settings Sections

- Keep the same order across platforms and languages: Server, Chat, Personalization, Appearance, Sync,
  Integrations, Support, About, App Data.
- Use one Integrations section and footer for Tools, web search, Manage Skills and MCP servers, in that order.
  Separate only these four groups. Within each group, use 8 pt spacing. Show the web search action,
  optional search tool picker, result stepper and one noninteractive status in that order. Place skills
  and MCP statuses below their actions and individual servers below the MCP status. Identify load and
  refresh actions by feature.
- On iOS and iPadOS, align the web search controls with the other Integrations labels and give each
  control row a minimum height of 44 pt. Keep the result label on one line, truncating in the middle
  when needed. Keep the numeric value fully visible.
- Use a secondary footnote with an information icon for setup, pending, empty and unavailable catalogs,
  a progress indicator during loading and a checkmark for availability counts. Use a red warning triangle
  for actual failures, including denied access. Allow messages to wrap. A missing optional catalog route
  is informational; retain the failure semantics for authorization and any previously discovered tools.

## Settings Support

- Show the Votice “Suggest Features” row unless `settings_section.feedback_option` is `false`.
- Use scalable Poppins SemiBold for Votice's `title3` headings and semantic system fonts for all other typography roles.
- Use OpenClient's adaptive accent for Votice actions, highlights, and accepted suggestions. Keep adaptive backgrounds
  and secondary text. Use orange for pending, indigo for in progress, green for completed, and red for blocked or rejected.
- Offer the Tip Jar only when RevenueCat is configured and `settings_section.tip_option` is not `false`.
  Apply this to Settings, requested presentations, banners, and What's New actions. Keep release notes visible
  when their tip action is unavailable.
- Keep the coffee row for non-subscribers. For active supporters, show a thank-you row with a text badge,
  accent styling for monthly support and a warm gold gradient with sparkles for annual support. Allow the
  badge to wrap below the title. Subscription checks must not block the rest of Settings.
- In the Tip Jar, replace subscription offers for active supporters with their current plan and optional
  one-time tips. Keep subscription management and restoration available even when the catalog fails to load.

## Model Parameter Editor

- Settings > Chat and each chat's Model Parameters action share the same modal editor and controls. The global editor saves
  installation defaults; the chat editor saves only conversation overrides. Save the four options together on Done; Reset
  clears the draft and takes effect on Done. Dismissing without Done discards edits. Explain whole-block precedence in the
  editor, and show conversation cost only when opened from a chat with available pricing and usage.

## Models Catalog

- When the saved chat default resolves to an installed or system device model or a chat choice in the server catalog,
  show a compact card above all sections. Fill the entire row with the monthly Settings supporter card's accent
  gradient. Center the source badge (On Device, Local, or Cloud) vertically with the chevron when inline, and let
  it wrap below the text when needed. Show the model name, its usual logo, and “Default for new chats”; indicate
  known device unavailability. Tapping the card opens the existing model details.
- Show any Server status immediately below the default model card, or first when the card is absent.
  Sort the remaining sections, including On Device, alphabetically by their titles in the app's language.
  Explain the default for new chats in the Local and Cloud footers.
- Show the first five models in catalog order in each On Device, Local, Cloud, and audio list. Only longer lists
  have a Show All (total) / Show Less button after the rows. Expand and collapse each section independently.
- Use the same provider logo in model rows, audio rows, and model details. Match the provider, not the model ID.
  Tint monochrome templates (OpenAI, Groq, xAI, LM Studio) with the primary color in both appearances;
  preserve full-color artwork.
- Center one spinner in the content area during the initial catalog load. Show the list as soon as server
  discovery finishes, fails or is skipped. After three seconds, reveal available on-device models even if the
  server is still loading. Move progress to the refresh icon and keep the list interactive. Subsequent refreshes
  use the same toolbar indicator without hiding the list. During pull-to-refresh, use only the native list indicator.
- Show the initial on-device inventory check in the storage footer. Keep download progress with its model.
- Present model details from the Models screen so catalog updates keep the sheet open. Resolve on-device details
  by model ID to reflect live download progress.

## Model Capability Editor

- Model Info includes an Automatic Capabilities toggle, enabled when no manual override exists. Automatic mode displays
  detected capabilities; manual mode starts from the effective selection and offers the existing capability flags except
  Text, which remains the fallback label rather than an editable switch.
- Edit a local draft in the detail sheet. Done saves the complete selection or removes the override in automatic mode;
  Cancel or dismiss discards edits. Explain server-specific precedence and that open chats keep their loaded capabilities.
- Update the Models list and its image/vision selectors after saving without refetching the catalog or notifying chats.
  Keep the server identity captured when the detail was opened so edits cannot be saved against a different server.
- On iOS, keep each Image and Vision selector on one line. Give the role label priority and truncate long model IDs
  in the closed selector; retain the full IDs in the menu.
- The Automatic Capabilities toggle hosts a shared TipKit tip explaining manual selection. Show it only in automatic mode,
  invalidate it when the user switches to manual, and include it in the existing feature-tip eligibility reset.
- Sort capability labels in the Models list and detail (including manual toggles) using localized comparison of their
  translated labels.

## Advanced Server Settings

- Settings > Server opens Advanced Server Settings as a native shared sheet, with Send Chat ID above Custom Headers.
- Use the [draft editor layout](#modal-sheets) with Cancel and Done on all platforms.
- Send Chat ID is disabled by default and reveals a header-name field when enabled. Explain that the option is needed only
  for servers requiring a conversation identifier, that OpenClient supplies a stable ID for each chat, and that model listing
  and connection tests omit it. Never ask the user to enter the ID value. Validate the name and collisions with static headers.
- Each row edits a name and an initially concealed, revealable value, and supports explicit deletion. Add Header creates
  a draft row. Show validation errors beside the affected fields and disable Done while the draft is invalid.
- Cancel or dismiss discards modal edits. Done copies valid edits into the Server draft; the existing Server Save action
  persists URL, API key, static headers, and the optional chat-ID header name together, preserving capitalization and row order
  even when effective values are unchanged. Explain this two-step behavior in the sheet. Test Connection uses that draft,
  omitting the automatic chat-ID header.
- Applying changed headers clears the saved/connection status. A failed save retains the draft and the existing persistence
  error/retry presentation. Editing server configuration cancels checks and rejects their stale completions.

## Visible States

- New or materially changed primary surfaces must distinguish loading, unavailable, empty, and failed states rather than
  presenting unexplained blank content. Structural subviews may intentionally render no content.
- Reuse the feature's existing loading, empty, error, disconnected, disabled, and in-progress presentations.
- Keep recoverable errors near their context with an available recovery action when one exists; reserve blocking
  presentation for decisions that require it.
- Do not expose raw implementation errors or credentials in user-facing UI.
