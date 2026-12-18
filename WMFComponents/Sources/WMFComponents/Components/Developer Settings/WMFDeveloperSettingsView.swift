import Foundation
import SwiftUI
import Combine
import WMFData

struct WMFDeveloperSettingsView: View {

    @ObservedObject var viewModel: WMFDeveloperSettingsViewModel
    @ObservedObject var appEnvironment = WMFAppEnvironment.current

    var theme: WMFTheme { appEnvironment.theme }

    var body: some View {
        List {

            Section {
                Toggle("Enable Developer Mode", isOn: $viewModel.enableDeveloperMode)
            }
            .listRowBackground(rowBackground)

            Section {
                Toggle("Enable Community Feed", isOn: $viewModel.enableCommunityFeed)
                captionedRow(caption: "Turns on the For You modules that are not released yet (T446651). Includes: Random article module (T431051), Games module (T430755), Places of interest module (T430744). Hides the Explore game card.") {
                    Toggle("Enable New For You Modules", isOn: $viewModel.enableNewForYouModules)
                }
            } header: {
                sectionHeader("For You")
            }
            .listRowBackground(rowBackground)

            Section {
                captionedRow(caption: "Turns on the Revision History Comic, which is not released yet (T445639). For now this adds a Comic row to the profile menu (T448988). The row opens a placeholder alert until the comic reader is ready.") {
                    Toggle("Enable Comic", isOn: $viewModel.enableComic)
                }
                captionedRow(caption: "Shows the dot on the Comic row. The dot has no other trigger until the episode manifest exists (T448982).") {
                    Toggle("Show Comic Entry Point Indicator", isOn: $viewModel.forceComicEntryPointIndicator)
                }
                captionedRow(caption: "Uses the bundled comic JSON instead of the remote config, until the remote config has the final comic data (T449533). With this off, Enable Comic only uses the remote config.") {
                    Toggle("Use Local Comic Config", isOn: $viewModel.useLocalComicConfig)
                }
                .disabled(!viewModel.enableComic)
            } header: {
                sectionHeader("Comic")
            }
            .listRowBackground(rowBackground)

            Section {
                Button {
                    viewModel.copyAppInstallID()
                } label: {
                    HStack {
                        Text(viewModel.appInstallID ?? "Unavailable")
                            .font(Font(WMFFont.for(.callout)))
                        Spacer()
                        if let copyIcon = WMFSFSymbolIcon.for(symbol: .docOnDoc) {
                            Image(uiImage: copyIcon)
                        }
                    }
                    .foregroundStyle(Color(theme.link))
                }
            } header: {
                sectionHeader("App install ID")
            } footer: {
                sectionFooter("Tap to copy. Use it to find this install's errors in Logstash.")
            }
            .listRowBackground(rowBackground)

            Section {
                captionedRow(caption: "Always show the entry point. When this is off, the other Year in Review settings have no effect.") {
                    Toggle("Show Year in Review 2026", isOn: $viewModel.forceYiREntryPoint2026)
                }
                captionedRow(caption: "Overrides the entry points and the announcement that the reading history selects. Data-rich is 3 or more articles read from January 1 to November 30.") {
                    Picker("Force Entry Point", selection: $viewModel.forceYiRDataState) {
                        Text("Off").tag(WMFYearInReviewDataController.YiRDataState?.none)
                        Text("Data-rich").tag(WMFYearInReviewDataController.YiRDataState?.some(.dataRich))
                        Text("Low-data").tag(WMFYearInReviewDataController.YiRDataState?.some(.lowData))
                    }
                    .tint(Color(theme.secondaryText))
                }
                .disabled(!viewModel.forceYiREntryPoint2026)
                captionedRow(caption: "Overrides the slides that the log in state and the personalized data select, also for logged-out users. All Empty States shows the empty version of each personalized slide.") {
                    Picker("Force Slides", selection: $viewModel.forceYiRSlidesExperience) {
                        Text("Off").tag(WMFYearInReviewDataController.YiRForcedSlidesExperience?.none)
                        Text("Personalized").tag(WMFYearInReviewDataController.YiRForcedSlidesExperience?.some(.personalized))
                        Text("Collective").tag(WMFYearInReviewDataController.YiRForcedSlidesExperience?.some(.collective))
                        Text("All Empty States").tag(WMFYearInReviewDataController.YiRForcedSlidesExperience?.some(.allEmptyStates))
                    }
                    .tint(Color(theme.secondaryText))
                }
                .disabled(!viewModel.forceYiREntryPoint2026)
                captionedRow(caption: "Shows the announcement on every eligible app open, without the remote config, the settings toggle, the country gate, or the already seen state.") {
                    Toggle("Force Year in Review 2026 Announcement", isOn: $viewModel.forceYiR2026Announcement)
                }
                .disabled(!viewModel.forceYiREntryPoint2026)
                captionedRow(caption: "Forgets that the swipe-up hint on the first slide was seen, so it shows again the next time the slides open.") {
                    Button {
                        viewModel.resetYiRSwipeOnboarding()
                    } label: {
                        Text("Reset Year in Review swipe hint")
                            .foregroundStyle(Color(theme.link))
                    }
                }
                captionedRow(caption: "Forgets that the announcement, the intro slide, the swipe hint, the survey and the badges were seen. Keeps the report and the Settings toggle.") {
                    Button {
                        viewModel.resetYiRSeenState()
                    } label: {
                        Text("Reset Year in Review 2026")
                            .foregroundStyle(Color(theme.link))
                    }
                }
                if viewModel.regenerateYiR2026Report != nil {
                    captionedRow(caption: "Deletes the report and builds it again from your current reading history, frozen slides too. To try a new state, clear your history, read some articles, then tap this.") {
                        Button {
                            viewModel.tappedRegenerateYiR2026Report()
                        } label: {
                            HStack {
                                Text("Regenerate Year in Review 2026 Report")
                                    .foregroundStyle(Color(theme.link))
                                Spacer()
                                if viewModel.isRegeneratingYiR2026Report {
                                    ProgressView()
                                }
                            }
                        }
                    }
                    .disabled(!viewModel.forceYiREntryPoint2026 || viewModel.isRegeneratingYiR2026Report)
                }
                captionedRow(caption: "Overrides the persisted end screen cards A/B bucket at read time. Group B adds the games and interests cards. Readers whose primary app language has no game stay out of the experiment. Off clears the bucket and the exposure, so the next end screen rolls a new bucket.") {
                    Picker("Force End Cards Group", selection: $viewModel.forceYiREndCardsExperimentAssignment) {
                        Text("Off").tag(WMFYearInReviewEndCardsDataController.Assignment?.none)
                        Text("Control (A)").tag(WMFYearInReviewEndCardsDataController.Assignment?.some(.control))
                        Text("Group B").tag(WMFYearInReviewEndCardsDataController.Assignment?.some(.groupB))
                    }
                    .tint(Color(theme.secondaryText))
                }
            } header: {
                sectionHeader("Year in Review")
            }
            .listRowBackground(rowBackground)

            Section {
                captionedRow(caption: "Fakes a successful donation without a real charge. The native form skips the payment submission, and the web form goes straight to the thank you page.") {
                    Toggle(viewModel.localizedStrings.bypassDonation, isOn: $viewModel.bypassDonation)
                }
                Toggle("Bypass Reminder Daily Limit", isOn: $viewModel.bypassDonationReminderDailyLimit)
                captionedRow(caption: "Changes the date the donation reminder end gate treats as today; reading progress, the daily limit, and networking keep using the real device date.") {
                    Toggle("Override Current Date", isOn: $viewModel.overrideFundraisingCurrentDate)
                }
                if viewModel.overrideFundraisingCurrentDate {
                    DatePicker(
                        "Overridden current date",
                        selection: $viewModel.fundraisingCurrentDate,
                        in: viewModel.fundraisingOverrideDateRange,
                        displayedComponents: .date
                    )
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(Color(theme.link))
                }
                captionedRow(caption: "Ignores country and language settings. Only works if there is an active campaign.") {
                    Toggle("Force Fundraising Campaign Banner", isOn: $viewModel.forceFundraisingCampaignBanner)
                }
                captionedRow(caption: "Fetches the donate and campaign configs from test.wikipedia.org instead of donate.wikimedia.org; toggling clears the cached configs and refetches immediately.") {
                    Toggle("Use Test Wiki Donate Configs", isOn: $viewModel.useTestWikiDonateConfigs)
                }
                captionedRow(caption: "Skips the getPaymentMethods API call and enables Apple Pay with the standard card networks; use it when the payments API rate limits the device.") {
                    Toggle("Use Hardcoded Payment Methods", isOn: $viewModel.useHardcodedPaymentMethods)
                }
                captionedRow(caption: "Overrides the persisted A/B/C bucket at read time; switching it back to Off restores the persisted bucket.") {
                    Picker("Force Reminder Experiment Group", selection: $viewModel.forceDonationReminderExperimentAssignment) {
                        Text("Off").tag(WMFDonationReminderDataController.ExperimentAssignment?.none)
                        Text("Control (A)").tag(WMFDonationReminderDataController.ExperimentAssignment?.some(.control))
                        Text("Group B").tag(WMFDonationReminderDataController.ExperimentAssignment?.some(.groupB))
                        Text("Group C").tag(WMFDonationReminderDataController.ExperimentAssignment?.some(.groupC))
                    }
                    .tint(Color(theme.secondaryText))
                }
                captionedRow(caption: "Resets \"maybe later\" / \"already donated\", the local donation history, the saved donation reminder, the experiment bucket, and the wrap-up card, so the banner can show again and the next Maybe Later re-rolls the A/B/C assignment.") {
                    Button {
                        viewModel.clearFundraisingCampaignPersistence()
                    } label: {
                        Text("Clear banner prompt state and donation history")
                            .foregroundStyle(Color(theme.link))
                    }
                }
            } header: {
                sectionHeader("Fundraising")
            }
            .listRowBackground(rowBackground)

            Section {
                captionedRow(caption: "Keeps the semantic search entry point hidden in production. Without this, no gate below is evaluated.") {
                    Toggle("Enable Semantic Search", isOn: $viewModel.enableSemanticSearch)
                }
                captionedRow(caption: "Overrides the persisted A/B bucket at read time; the target language gate still applies. Switching it back to Off restores the persisted bucket.") {
                    Picker("Force Experiment Group", selection: $viewModel.forceSemanticSearchExperimentAssignment) {
                        Text("Off").tag(WMFSemanticSearchDataController.ExperimentAssignment?.none)
                        Text("Control (A)").tag(WMFSemanticSearchDataController.ExperimentAssignment?.some(.control))
                        Text("Group B").tag(WMFSemanticSearchDataController.ExperimentAssignment?.some(.groupB))
                    }
                    .tint(Color(theme.secondaryText))
                }
                captionedRow(caption: "Removes the persisted bucket so the next eligible search re-rolls the A/B assignment.") {
                    Button {
                        viewModel.clearSemanticSearchExperimentAssignment()
                    } label: {
                        Text("Clear experiment assignment")
                            .foregroundStyle(Color(theme.link))
                    }
                }
                captionedRow(caption: "Forgets the hidden state and the first use, so the entry point shows again with Try it now.") {
                    Button {
                        viewModel.resetSemanticSearchEntryPoint()
                    } label: {
                        Text("Reset entry point")
                            .foregroundStyle(Color(theme.link))
                    }
                }
            } header: {
                sectionHeader("Semantic Search")
            }
            .listRowBackground(rowBackground)

            Section {
                captionedRow(caption: "Local flag for semantic search interleaved (phase 2, experiment 2) until a remote config key powers it. Has no effect while Enable Semantic Search (Dive) is on. Target languages: fr, ar, ja.") {
                    Toggle("Enable Semantic Search Interleaved", isOn: $viewModel.enableSemanticSearchInterleaved)
                }
                captionedRow(caption: "Labels each row of the interleaved list with the request that gave it (lexical prefix, lexical full text or semantic) and the state the list ended in.") {
                    Toggle("Show Source Badge", isOn: $viewModel.showSemanticSearchInterleavedSourceBadge)
                }
                captionedRow(caption: "Overrides the persisted bucket at read time. Switching it back to Off restores the persisted bucket.") {
                    Picker("Force Experiment Group", selection: $viewModel.forceSemanticSearchInterleavedExperimentAssignment) {
                        Text("Off").tag(WMFSemanticSearchInterleavedDataController.ExperimentAssignment?.none)
                        Text("Control").tag(WMFSemanticSearchInterleavedDataController.ExperimentAssignment?.some(.control))
                        Text("Treatment").tag(WMFSemanticSearchInterleavedDataController.ExperimentAssignment?.some(.treatment))
                    }
                    .tint(Color(theme.secondaryText))
                }
                captionedRow(caption: "Adds this language to the target languages (fr, ar, ja), so searches in it enroll and interleave.") {
                    Picker("Add Target Language", selection: $viewModel.addSemanticSearchInterleavedTargetLanguageCode) {
                        Text("Off").tag(String?.none)
                        Text("English (en)").tag(String?.some("en"))
                    }
                    .tint(Color(theme.secondaryText))
                }
                captionedRow(caption: "Forces what the lexical and semantic requests do for treatment readers, to reach every fallback state. Needs the treatment arm and a target language.") {
                    Picker("Force Retrieval State", selection: $viewModel.forceSemanticSearchInterleavedRetrievalScenario) {
                        Text("Off").tag(WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario?.none)
                        Text("Semantic times out").tag(WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario?.some(.semanticTimesOut))
                        Text("Semantic fails").tag(WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario?.some(.semanticFails))
                        Text("Semantic rate limited").tag(WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario?.some(.semanticRateLimited))
                        Text("Semantic returns nothing").tag(WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario?.some(.semanticReturnsNothing))
                        Text("Lexical returns nothing (semantic only)").tag(WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario?.some(.lexicalReturnsNothing))
                        Text("Lexical fails (semantic only)").tag(WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario?.some(.lexicalFails))
                        Text("Both return nothing").tag(WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario?.some(.bothReturnNothing))
                        Text("Both fail").tag(WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario?.some(.bothFail))
                    }
                    .tint(Color(theme.secondaryText))
                }
                captionedRow(caption: "Removes the persisted bucket so the next eligible search re-rolls the assignment.") {
                    Button {
                        viewModel.clearSemanticSearchInterleavedExperimentAssignment()
                    } label: {
                        Text("Clear experiment assignment")
                            .foregroundStyle(Color(theme.link))
                    }
                }
            } header: {
                sectionHeader("Semantic Search Interleaved")
            }
            .listRowBackground(rowBackground)

            Section {
                captionedRow(caption: "Forces Discover on without the remote feature config. In production the remote key discoverExperimentEnabled turns it on. Without either, no gate below is evaluated.") {
                    Toggle("Force Discover On", isOn: $viewModel.enableDiscover)
                }
                captionedRow(caption: "Overrides the persisted A/B bucket at read time. Switching it back to Off restores the persisted bucket.") {
                    Picker("Force Experiment Group", selection: $viewModel.forceDiscoverExperimentAssignment) {
                        Text("Off").tag(WMFDiscoverDataController.ExperimentAssignment?.none)
                        Text("Control (A)").tag(WMFDiscoverDataController.ExperimentAssignment?.some(.control))
                        Text("Group B").tag(WMFDiscoverDataController.ExperimentAssignment?.some(.groupB))
                    }
                    .tint(Color(theme.secondaryText))
                }
                captionedRow(caption: "Removes the persisted bucket so the next visit to Saved re-rolls the A/B assignment.") {
                    Button {
                        viewModel.clearDiscoverExperimentAssignment()
                    } label: {
                        Text("Clear experiment assignment")
                            .foregroundStyle(Color(theme.link))
                    }
                }
                captionedRow(caption: "Forgets the answer to the onboarding card, so the card and the Saved tab badge show again.") {
                    Button {
                        viewModel.resetDiscoverAnnouncement()
                    } label: {
                        Text("Reset onboarding card")
                            .foregroundStyle(Color(theme.link))
                    }
                }
            } header: {
                sectionHeader("Discover")
            }
            .listRowBackground(rowBackground)

            if let widgetDiagnostics = viewModel.widgetDiagnostics {
                Section {
                    ForEach(Array(widgetDiagnostics.cacheSummaryLines.enumerated()), id: \.offset) { _, line in
                        diagnosticLine(line)
                    }
                    Button {
                        viewModel.clearWidgetCacheAndReloadWidgets()
                    } label: {
                        Text("Clear cache and reload widgets")
                            .foregroundStyle(Color(theme.link))
                    }
                } header: {
                    sectionHeader("Widgets")
                } footer: {
                    sectionFooter("Cached feed content shared by the Featured Article, Top Read and Picture of the Day widgets.")
                }
                .listRowBackground(rowBackground)

                Section {
                    if widgetDiagnostics.lastFetchLines.isEmpty {
                        diagnosticLine("No widget fetch recorded yet.")
                    } else {
                        ForEach(Array(widgetDiagnostics.lastFetchLines.enumerated()), id: \.offset) { _, line in
                            diagnosticLine(line)
                        }
                    }
                } header: {
                    sectionHeader("Last widget fetch")
                } footer: {
                    sectionFooter("A section that failed to decode is listed with the JSON path that broke. Dropped elements are articles or events skipped inside a section.")
                }
                .listRowBackground(rowBackground)
            }

            Section {
                captionedRow(caption: "Schedules a once-daily notification for today's top read article from background app refresh. Turning this off cancels any notification waiting to fire.") {
                    Toggle("Daily Top Read Notifications", isOn: $viewModel.enableDailyTopReadNotifications)
                }
                ForEach(Array(viewModel.localNotificationLogSummaryLines.enumerated()), id: \.offset) { _, line in
                    diagnosticLine(line)
                }
                captionedRow(caption: "Shares the full log as JSON, e.g. via AirDrop.") {
                    Button {
                        viewModel.exportLocalNotificationLog()
                    } label: {
                        Text("Export notification log")
                            .foregroundStyle(Color(theme.link))
                    }
                }
                captionedRow(caption: "Forgets that a notification was scheduled today, or that today's Top Read list was viewed, so the next refresh can schedule again.") {
                    Button {
                        viewModel.resetLocalNotificationHandledDays()
                    } label: {
                        Text("Reset daily notification state")
                            .foregroundStyle(Color(theme.link))
                    }
                }
                if viewModel.localNotificationActions != nil {
                    captionedRow(caption: "Runs the daily top read scheduling now, the same way background app refresh does. The log records it with app state \"active\", so it is distinguishable from real background runs.") {
                        Button {
                            viewModel.runDailyTopReadRefreshNow()
                        } label: {
                            Text("Run notification refresh now")
                                .foregroundStyle(Color(theme.link))
                        }
                    }
                }
                Button {
                    viewModel.clearLocalNotificationLog()
                } label: {
                    Text("Clear notification log")
                        .foregroundStyle(Color(theme.destructive))
                }
            } header: {
                sectionHeader("Local Notifications")
            }
            .listRowBackground(rowBackground)

            Section {
                Text(viewModel.eventLoggingDiagnosticsText)
                    .font(.footnote.monospaced())
                    .foregroundStyle(Color(theme.text))
                    .textSelection(.enabled)
                Button {
                    viewModel.resetEventLoggingDiagnostics()
                } label: {
                    Text("Reset counters")
                        .foregroundStyle(Color(theme.link))
                }
                if viewModel.showsAnalyticsInspectorToggle {
                    captionedRow(caption: "Shows a floating pill with the last analytics event. Tap it to list, search and share every event since the app opened.", control: {
                        Toggle("Show Analytics Inspector", isOn: $viewModel.showAnalyticsInspector)
                    })
                }
            } header: {
                sectionHeader("Event Logging")
            }
            .listRowBackground(rowBackground)

            ForEach(viewModel.formViewModel.sections) { section in
                if let selectSection = section as? WMFFormSectionSelectViewModel {
                    WMFFormSectionSelectView(viewModel: selectSection)
                        .listRowBackground(rowBackground)
                }
            }
            
            Section {
                Button {
                    viewModel.presentImageViewerDemo?()
                } label: {
                    Text("Present image viewer demo")
                        .font(Font(WMFFont.for(.callout)))
                        .foregroundStyle(Color(theme.link))
                }
            }
            .listRowBackground(rowBackground)
        }
        .listStyle(InsetGroupedListStyle())
        .alert(
            "Year in Review 2026 Report",
            isPresented: Binding(
                get: { viewModel.yiR2026ReportAlertMessage != nil },
                set: { if !$0 { viewModel.yiR2026ReportAlertMessage = nil } }
            ),
            presenting: viewModel.yiR2026ReportAlertMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
        .listBackgroundColor(Color(theme.baseBackground))
        .foregroundStyle(Color(theme.text))
        .toggleStyle(SwitchToggleStyle(tint: Color(theme.accent)))
        .onAppear {
            viewModel.refreshEventLoggingDiagnostics()
        }
        .task {
            await viewModel.loadLocalNotificationLogSummary()
        }
        .sheet(item: $viewModel.localNotificationLogExportFile) { file in
            WMFDeveloperSettingsShareSheet(activityItems: [file.url])
        }
    }

    private var rowBackground: some View {
        Color(theme.paperBackground).edgesIgnoringSafeArea([.all])
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(Font(WMFFont.for(.boldFootnote)))
            .foregroundStyle(Color(theme.secondaryText))
    }

    private func sectionFooter(_ text: String) -> some View {
        Text(text)
            .font(Font(WMFFont.for(.caption1)))
            .foregroundStyle(Color(theme.secondaryText))
    }

    private func diagnosticLine(_ line: String) -> some View {
        Text(line)
            .font(Font(WMFFont.for(.caption1)))
            .foregroundStyle(Color(theme.text))
            .textSelection(.enabled)
    }

    private func captionedRow(caption: String, @ViewBuilder control: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            control()
            Text(caption)
                .font(Font(WMFFont.for(.caption1)))
                .foregroundStyle(Color(theme.secondaryText))
        }
    }
}

private struct WMFDeveloperSettingsShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) { }
}
