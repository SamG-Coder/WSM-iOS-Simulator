#!/bin/zsh
# Aggressive iOS Simulator optimizer (v3 - profiled on iOS 26.5).
# Disables Liquid Glass blurs, bezel chrome, widgets, live posters, Spotlight,
# Mail/iCloud, ScreenTime, Translation, Siri, and 65+ background iOS daemons.
devices=~/Library/Developer/CoreSimulator/Devices
defaults write com.apple.iphonesimulator ShowChrome -bool false
defaults write com.apple.iphonesimulator OptimizeRenderingForWindowScale -bool true
defaults write com.apple.iphonesimulator GraphicsQualityOverride -int 10
defaults write com.apple.iphonesimulator SlowAnimations -bool false
defaults write com.apple.iphonesimulator MetalPreferDiscreteGPU -bool true
defaults write com.apple.CoreSimulator.IndigoFramebufferServices FramebufferRendererHint 1

xcrun simctl list devices booted 2>/dev/null | sed -nE 's/.*\(([0-9A-F-]{36})\) \(Booted\).*/\1/p' | while read -r udid; do
    marker="$devices/$udid/data/Library/Preferences/.wsm-tuned-v3"
    [[ "$1" != "--force" && -f "$marker" ]] && continue
    run() { xcrun simctl spawn "$udid" "$@" >/dev/null 2>&1; }
    # Eliminate Liquid Glass live blurs & heavy system transitions
    run defaults write com.apple.Accessibility ReduceMotionEnabled -bool true
    run defaults write com.apple.Accessibility ReduceTransparencyEnabled -bool true
    run defaults write com.apple.Accessibility EnhancedBackgroundContrastEnabled -bool true
    # Disable exact case-sensitive iOS background daemons (profiled on iOS 26.5)
    for s in \
        searchd corespotlightservice mediaanalysisd mediaanalysisd.service photoanalysisd suggestd siriknowledged \
        spotlightknowledged spotlightknowledged.updater biomesyncd knowledgeconstructiond \
        intelligenceplatformd intelligencetasksd intelligenceflowd intelligencecontextd callintelligenced \
        PosterBoard chronod swcd icloudmailagent email.maild translationd \
        ScreenTimeAgent ScreenTimeSettingsAgent contacts.postersyncd finhealthd \
        remotemanagementd RemoteManagementAgent assistantd assistant_service assistant_cdmd \
        siriactionsd siriinferenced sirittsd mediaremoted MediaRemoteUI \
        diagnosticextensionsd MapKit.SnapshotService Maps.geocorrectiond Maps.destinationd \
        Maps.mapssyncd Maps.mapspushd GeoServices.MapsOfflineServices ShortcutsUI \
        apsd cloudd bird accountsd calaccessd contactsdonationagent gamed healthd healthappd \
        healthcontentd healtheventsd healthrecordsd homed itunesstored passd weatherd newsd \
        nanonewscd nanomapscd tipsd adprivacyd analyticsd diagnosticd osanalyticshelper \
        spindump symptomsd duetexpertd routined geod locationd remindd sharingd rapportd \
        familycircled UsageTrackingAgent triald proactiveeventtracker parsecd assetsd \
        cloudphotod photolibraryd medialibraryd videosubscriptionsd tvremoted mlhostd; do
        run launchctl disable "system/com.apple.$s" &
        run launchctl bootout "system/com.apple.$s" &
        (( ++n % 12 == 0 )) && wait
    done
    wait
    # Terminate already-spawned widget/poster/spotlight extensions immediately
    pkill -9 -f "Unity2025Poster|WidgetRenderer_Default|GeneralMapsWidget|RemindersWidgetExtension|NewsToday2|HealthMedicationsWidgetExtension|HealthPlansWidgetExtension|AdaptiveMusicWidget|ScreenTimeWidgetIntentsExtension|ShortcutsTopHitsExtension|BackgroundShortcutRunner" 2>/dev/null || true
    touch "$marker" && echo "TUNED_V3 $udid"
done
xcrun simctl list devices 2>/dev/null | grep -q "(Booting)" && echo "BOOTING"
exit 0
