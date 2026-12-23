import Foundation
import MudletCore

/// The app's words for the settings catalogue, by a row's id: its label, the line under it, the words search finds it
/// by besides those, its options' labels and its value; and each page's title, summary and symbol.
enum SettingsText {
    static func label(_ id: String) -> LocalizedStringResource? {
        switch id {
        case "appLanguage": .settingsLanguage
        case "consoleBufferSize": .settingsConsoleBuffer
        case "useMaxConsoleBufferSize": .settingsConsoleBufferMax
        case "enableOSC8Hyperlinks": .settingsGameLinks
        case "alertOnNewData": .settingsAlertOnNewData
        case "borderTop": .settingsBorderTop
        case "borderBottom": .settingsBorderBottom
        case "borderLeft": .settingsBorderLeft
        case "borderRight": .settingsBorderRight
        case "clearBorders": .settingsBordersClear
        case "undoServerWrap": .settingsUndoWrap
        case "undoServerWrapWidth": .settingsUndoWrapWidth
        case "serverMayRedefineColors": .settingsGameChangesColours
        case "foregroundColor": .settingsColourForeground
        case "backgroundColor": .settingsColourBackground
        case "commandForegroundColor": .settingsColourCommandForeground
        case "commandBackgroundColor": .settingsColourCommandBackground
        case "ansiBlack": .settingsColourBlack
        case "ansiRed": .settingsColourRed
        case "ansiGreen": .settingsColourGreen
        case "ansiYellow": .settingsColourYellow
        case "ansiBlue": .settingsColourBlue
        case "ansiMagenta": .settingsColourMagenta
        case "ansiCyan": .settingsColourCyan
        case "ansiWhite": .settingsColourWhite
        case "ansiLightBlack": .settingsColourLightBlack
        case "ansiLightRed": .settingsColourLightRed
        case "ansiLightGreen": .settingsColourLightGreen
        case "ansiLightYellow": .settingsColourLightYellow
        case "ansiLightBlue": .settingsColourLightBlue
        case "ansiLightMagenta": .settingsColourLightMagenta
        case "ansiLightCyan": .settingsColourLightCyan
        case "ansiLightWhite": .settingsColourLightWhite
        case "mapRoomSize": .settingsMapRoomSize
        case "mapExitSize": .settingsMapExitSize
        case "mapShowRoomBorders": .settingsMapRoomBorders
        case "mapRoomBorderSize": .settingsMapBorderSize
        case "mapLargeAreaExitArrows": .settingsMapLargeAreaExitArrows
        case "mapPlayerRoomStyle": .settingsMapPlayerRoom
        case "mapPlayerRoomOuterDiameter": .settingsMapPlayerRoomOuterDiameter
        case "mapPlayerRoomInnerDiameter": .settingsMapPlayerRoomInnerDiameter
        case "mapPlayerRoomOuterColor": .settingsMapPlayerRoomOuterColour
        case "mapPlayerRoomInnerColor": .settingsMapPlayerRoomInnerColour
        case "mapBackgroundColor": .settingsMapColourBackground
        case "mapLinkColor": .settingsMapColourLink
        case "mapRoomBorderColor": .settingsMapColourRoomBorder
        case "mapRoomCollisionBorderColor": .settingsMapColourCollisionBorder
        case "mapLowerLevelColor": .settingsMapColourLowerLevel
        case "mapUpperLevelColor": .settingsMapColourUpperLevel
        case "mapGridColor": .settingsMapColourGrid
        case "mapAnsiBlack": .settingsColourBlack
        case "mapAnsiRed": .settingsColourRed
        case "mapAnsiGreen": .settingsColourGreen
        case "mapAnsiYellow": .settingsColourYellow
        case "mapAnsiBlue": .settingsColourBlue
        case "mapAnsiMagenta": .settingsColourMagenta
        case "mapAnsiCyan": .settingsColourCyan
        case "mapAnsiWhite": .settingsColourWhite
        case "mapAnsiLightBlack": .settingsColourLightBlack
        case "mapAnsiLightRed": .settingsColourLightRed
        case "mapAnsiLightGreen": .settingsColourLightGreen
        case "mapAnsiLightYellow": .settingsColourLightYellow
        case "mapAnsiLightBlue": .settingsColourLightBlue
        case "mapAnsiLightMagenta": .settingsColourLightMagenta
        case "mapAnsiLightCyan": .settingsColourLightCyan
        case "mapAnsiLightWhite": .settingsColourLightWhite
        case "announceIncomingText": .settingsReadNewText
        case "advertiseScreenReader": .settingsAdvertiseScreenReader
        case "blankLinesBehaviour": .settingsBlankLines
        case "caretShortcut": .settingsCaretKey
        case "enableClosedCaption": .settingsClosedCaptions
        case "enableBlinkText": .settingsBlinkText
        case "showSentText": .settingsSentText
        case "inputLineStrictUnixEndings": .settingsUnixLineEndings
        case "autoClearInputLine": .settingsClearInput
        case "commandSeparator": .settingsCommandSeparator
        case "highlightHistory": .settingsHighlightHistory
        case "disablePasswordMasking": .settingsShowPasswords
        case "runAllKeyMatches": .settingsRunAllKeyBindings
        case "serverEncoding": .settingsServerEncoding
        case "askTlsAvailable": .settingsOfferSecure
        case "enableGMCP": .settingsGmcp
        case "enableMSDP": .settingsMsdp
        case "enableMSSP": .settingsMssp
        case "enableMSP": .settingsMsp
        case "enableMXP": .settingsMxp
        case "enableMTTS": .settingsMtts
        case "enableMNES": .settingsMnes
        case "enableNAWS": .settingsNaws
        case "enableCHARSET": .settingsCharset
        case "enableNEWENVIRON": .settingsNewEnviron
        case "muteMediaAPI": .settingsMuteScripts
        case "muteMediaGame": .settingsMuteGame
        case "specialForceCompressionOff": .settingsForceCompressionOff
        case "specialForceGAOff": .settingsForceGaOff
        case "fixUnnecessaryLinebreaks": .settingsFixLinebreaks
        case "versionInTTYPE": .settingsVersionInTtype
        case "specialForceMXPProcessorOn": .settingsForceMxpOn
        case "lazyCaptureGlobals": .settingsLazyTriggerVariables
        case "echoLuaErrors": .settingsShowScriptErrors
        case "acceptServerGUI": .settingsGameInstallsPackages
        case "acceptServerMedia": .settingsGamePlaysMedia
        case "sslIgnoreExpired": .settingsAcceptExpiredCertificate
        case "sslIgnoreSelfSigned": .settingsAcceptSelfSignedCertificate
        case "sslIgnoreAll": .settingsAcceptAnyCertificate
        case "clearStoredMedia": .settingsClearMedia
        case "logInHTML": .settingsLogHtml
        case "logTimestamps": .settingsLogTimestamps
        case "logFileName": .settingsLogFileName
        case "logFileNameFormat": .settingsLogNameFormat
        case "textSizeSp": .settingsTextSize
        case "consoleFont": .settingsConsoleFont
        case "movementPad": .settingsMovementPad
        case "mapBehindText": .settingsMapBehindText
        case "mapInCorner": .settingsMapInCorner
        case "mapBesideText": .settingsMapBesideText
        case "notificationGameText": .settingsGameTextInNotifications
        case "scriptSpeechThroughTalkBack": .settingsScriptSpeechVoiceOver
        case "movementPadOverText": .settingsMovementPadOverText
        case "movementPadDesign": .settingsMovementPadDesign
        case "scriptEditorDesign": .settingsScriptEditorDesign
        case "movementPadSide": .settingsMovementPadSide
        default: nil
        }
    }

    static func hint(_ id: String) -> LocalizedStringResource? {
        switch id {
        case "appLanguage": .settingsLanguageHint
        case "consoleBufferSize": .settingsConsoleBufferHint
        case "useMaxConsoleBufferSize": .settingsConsoleBufferMaxHint
        case "enableOSC8Hyperlinks": .settingsGameLinksHint
        case "alertOnNewData": .settingsAlertOnNewDataHint
        case "borderTop": .settingsBorderTopHint
        case "borderBottom": .settingsBorderBottomHint
        case "borderLeft": .settingsBorderLeftHint
        case "borderRight": .settingsBorderRightHint
        case "clearBorders": .settingsBordersClearHint
        case "undoServerWrap": .settingsUndoWrapHint
        case "undoServerWrapWidth": .settingsUndoWrapWidthHint
        case "serverMayRedefineColors": .settingsGameChangesColoursHint
        case "mapRoomSize": .settingsMapRoomSizeHint
        case "mapExitSize": .settingsMapExitSizeHint
        case "mapShowRoomBorders": .settingsMapRoomBordersHint
        case "mapRoomBorderSize": .settingsMapBorderSizeHint
        case "mapLargeAreaExitArrows": .settingsMapLargeAreaExitArrowsHint
        case "mapPlayerRoomOuterDiameter": .settingsMapPlayerRoomOuterDiameterHint
        case "mapPlayerRoomInnerDiameter": .settingsMapPlayerRoomInnerDiameterHint
        case "announceIncomingText": .settingsReadNewTextHint
        case "advertiseScreenReader": .settingsAdvertiseScreenReaderHint
        case "enableClosedCaption": .settingsClosedCaptionsHint
        case "enableBlinkText": .settingsBlinkTextHint
        case "inputLineStrictUnixEndings": .settingsUnixLineEndingsHint
        case "autoClearInputLine": .settingsClearInputHint
        case "commandSeparator": .settingsCommandSeparatorHint
        case "highlightHistory": .settingsHighlightHistoryHint
        case "disablePasswordMasking": .settingsShowPasswordsHint
        case "runAllKeyMatches": .settingsRunAllKeyBindingsHint
        case "serverEncoding": .settingsServerEncodingHint
        case "askTlsAvailable": .settingsOfferSecureHint
        case "enableGMCP": .settingsGmcpHint
        case "enableMSDP": .settingsMsdpHint
        case "enableMSSP": .settingsMsspHint
        case "enableMSP": .settingsMspHint
        case "enableMXP": .settingsMxpHint
        case "enableMTTS": .settingsMttsHint
        case "enableMNES": .settingsMnesHint
        case "enableNAWS": .settingsNawsHint
        case "enableCHARSET": .settingsCharsetHint
        case "enableNEWENVIRON": .settingsNewEnvironHint
        case "muteMediaAPI": .settingsMuteScriptsHint
        case "muteMediaGame": .settingsMuteGameHint
        case "specialForceCompressionOff": .settingsForceCompressionOffHint
        case "specialForceGAOff": .settingsForceGaOffHint
        case "fixUnnecessaryLinebreaks": .settingsFixLinebreaksHint
        case "versionInTTYPE": .settingsVersionInTtypeHint
        case "specialForceMXPProcessorOn": .settingsForceMxpOnHint
        case "lazyCaptureGlobals": .settingsLazyTriggerVariablesHint
        case "echoLuaErrors": .settingsShowScriptErrorsHint
        case "acceptServerGUI": .settingsGameInstallsPackagesHint
        case "acceptServerMedia": .settingsGamePlaysMediaHint
        case "sslIgnoreExpired": .settingsAcceptExpiredCertificateHint
        case "sslIgnoreSelfSigned": .settingsAcceptSelfSignedCertificateHint
        case "sslIgnoreAll": .settingsAcceptAnyCertificateHint
        case "clearStoredMedia": .settingsClearMediaHint
        case "logInHTML": .settingsLogHtmlHint
        case "logTimestamps": .settingsLogTimestampsHint
        case "logFileName": .settingsLogFileNameHint
        case "textSizeSp": .settingsTextSizeHint
        case "consoleFont": .settingsConsoleFontHint
        case "movementPad": .settingsMovementPadHint
        case "mapBehindText": .settingsMapBehindTextHint
        case "mapInCorner": .settingsMapInCornerHint
        case "mapBesideText": .settingsMapBesideTextHint
        case "notificationGameText": .settingsGameTextInNotificationsHint
        case "scriptSpeechThroughTalkBack": .settingsScriptSpeechVoiceOverHint
        case "movementPadOverText": .settingsMovementPadOverTextHint
        default: nil
        }
    }

    static func keywords(_ id: String) -> LocalizedStringResource? {
        switch id {
        case "appLanguage": .settingsLanguageKeywords
        case "consoleBufferSize": .settingsConsoleBufferKeywords
        case "useMaxConsoleBufferSize": .settingsConsoleBufferKeywords
        case "enableOSC8Hyperlinks": .settingsGameLinksKeywords
        case "alertOnNewData": .settingsAlertOnNewDataKeywords
        case "borderTop": .settingsBordersKeywords
        case "borderBottom": .settingsBordersKeywords
        case "borderLeft": .settingsBordersKeywords
        case "borderRight": .settingsBordersKeywords
        case "clearBorders": .settingsBordersKeywords
        case "undoServerWrap": .settingsUndoWrapKeywords
        case "undoServerWrapWidth": .settingsUndoWrapKeywords
        case "serverMayRedefineColors": .settingsColoursKeywords
        case "foregroundColor": .settingsColoursKeywords
        case "backgroundColor": .settingsColoursKeywords
        case "commandForegroundColor": .settingsColoursKeywords
        case "commandBackgroundColor": .settingsColoursKeywords
        case "ansiBlack": .settingsColoursKeywords
        case "ansiRed": .settingsColoursKeywords
        case "ansiGreen": .settingsColoursKeywords
        case "ansiYellow": .settingsColoursKeywords
        case "ansiBlue": .settingsColoursKeywords
        case "ansiMagenta": .settingsColoursKeywords
        case "ansiCyan": .settingsColoursKeywords
        case "ansiWhite": .settingsColoursKeywords
        case "ansiLightBlack": .settingsColoursKeywords
        case "ansiLightRed": .settingsColoursKeywords
        case "ansiLightGreen": .settingsColoursKeywords
        case "ansiLightYellow": .settingsColoursKeywords
        case "ansiLightBlue": .settingsColoursKeywords
        case "ansiLightMagenta": .settingsColoursKeywords
        case "ansiLightCyan": .settingsColoursKeywords
        case "ansiLightWhite": .settingsColoursKeywords
        case "mapRoomSize": .settingsMapSizeKeywords
        case "mapExitSize": .settingsMapSizeKeywords
        case "mapShowRoomBorders": .settingsMapSizeKeywords
        case "mapRoomBorderSize": .settingsMapSizeKeywords
        case "mapLargeAreaExitArrows": .settingsMapLargeAreaExitArrowsKeywords
        case "mapPlayerRoomStyle": .settingsMapPlayerRoomKeywords
        case "mapPlayerRoomOuterDiameter": .settingsMapPlayerRoomKeywords
        case "mapPlayerRoomInnerDiameter": .settingsMapPlayerRoomKeywords
        case "mapPlayerRoomOuterColor": .settingsMapPlayerRoomKeywords
        case "mapPlayerRoomInnerColor": .settingsMapPlayerRoomKeywords
        case "mapBackgroundColor": .settingsMapColoursKeywords
        case "mapLinkColor": .settingsMapColoursKeywords
        case "mapRoomBorderColor": .settingsMapColoursKeywords
        case "mapRoomCollisionBorderColor": .settingsMapColoursKeywords
        case "mapLowerLevelColor": .settingsMapColoursKeywords
        case "mapUpperLevelColor": .settingsMapColoursKeywords
        case "mapGridColor": .settingsMapColoursKeywords
        case "mapAnsiBlack": .settingsMapColoursKeywords
        case "mapAnsiRed": .settingsMapColoursKeywords
        case "mapAnsiGreen": .settingsMapColoursKeywords
        case "mapAnsiYellow": .settingsMapColoursKeywords
        case "mapAnsiBlue": .settingsMapColoursKeywords
        case "mapAnsiMagenta": .settingsMapColoursKeywords
        case "mapAnsiCyan": .settingsMapColoursKeywords
        case "mapAnsiWhite": .settingsMapColoursKeywords
        case "mapAnsiLightBlack": .settingsMapColoursKeywords
        case "mapAnsiLightRed": .settingsMapColoursKeywords
        case "mapAnsiLightGreen": .settingsMapColoursKeywords
        case "mapAnsiLightYellow": .settingsMapColoursKeywords
        case "mapAnsiLightBlue": .settingsMapColoursKeywords
        case "mapAnsiLightMagenta": .settingsMapColoursKeywords
        case "mapAnsiLightCyan": .settingsMapColoursKeywords
        case "mapAnsiLightWhite": .settingsMapColoursKeywords
        case "announceIncomingText": .settingsReadNewTextKeywords
        case "advertiseScreenReader": .settingsAdvertiseScreenReaderKeywords
        case "blankLinesBehaviour": .settingsBlankLinesKeywords
        case "caretShortcut": .settingsCaretKeyKeywords
        case "enableClosedCaption": .settingsClosedCaptionsKeywords
        case "enableBlinkText": .settingsBlinkTextKeywords
        case "showSentText": .settingsSentTextKeywords
        case "inputLineStrictUnixEndings": .settingsUnixLineEndingsKeywords
        case "autoClearInputLine": .settingsClearInputKeywords
        case "commandSeparator": .settingsCommandSeparatorKeywords
        case "highlightHistory": .settingsHighlightHistoryKeywords
        case "disablePasswordMasking": .settingsShowPasswordsKeywords
        case "runAllKeyMatches": .settingsRunAllKeyBindingsKeywords
        case "serverEncoding": .settingsServerEncodingKeywords
        case "askTlsAvailable": .settingsOfferSecureKeywords
        case "enableGMCP": .settingsProtocolKeywords
        case "enableMSDP": .settingsProtocolKeywords
        case "enableMSSP": .settingsProtocolKeywords
        case "enableMSP": .settingsProtocolKeywords
        case "enableMXP": .settingsProtocolKeywords
        case "enableMTTS": .settingsProtocolKeywords
        case "enableMNES": .settingsProtocolKeywords
        case "enableNAWS": .settingsProtocolKeywords
        case "enableCHARSET": .settingsProtocolKeywords
        case "enableNEWENVIRON": .settingsProtocolKeywords
        case "muteMediaAPI": .settingsMuteKeywords
        case "muteMediaGame": .settingsMuteKeywords
        case "specialForceCompressionOff": .settingsForceCompressionOffKeywords
        case "specialForceGAOff": .settingsForceGaOffKeywords
        case "fixUnnecessaryLinebreaks": .settingsFixLinebreaksKeywords
        case "versionInTTYPE": .settingsVersionInTtypeKeywords
        case "specialForceMXPProcessorOn": .settingsForceMxpOnKeywords
        case "lazyCaptureGlobals": .settingsLazyTriggerVariablesKeywords
        case "echoLuaErrors": .settingsShowScriptErrorsKeywords
        case "acceptServerGUI": .settingsGameInstallsPackagesKeywords
        case "acceptServerMedia": .settingsGamePlaysMediaKeywords
        case "sslIgnoreExpired": .settingsCertificateKeywords
        case "sslIgnoreSelfSigned": .settingsCertificateKeywords
        case "sslIgnoreAll": .settingsCertificateKeywords
        case "clearStoredMedia": .settingsClearMediaKeywords
        case "logInHTML": .settingsLogHtmlKeywords
        case "logTimestamps": .settingsLogTimestampsKeywords
        case "logFileName": .settingsLogFileNameKeywords
        case "logFileNameFormat": .settingsLogNameFormatKeywords
        case "textSizeSp": .settingsTextSizeKeywords
        case "consoleFont": .settingsConsoleFontKeywords
        case "movementPad": .settingsMovementPadKeywords
        case "mapBehindText": .settingsMapBehindTextKeywords
        case "mapInCorner": .settingsMapInCornerKeywords
        case "mapBesideText": .settingsMapBesideTextKeywords
        case "notificationGameText": .settingsGameTextInNotificationsKeywords
        case "scriptSpeechThroughTalkBack": .settingsScriptSpeechVoiceOverKeywords
        case "movementPadOverText": .settingsMovementPadOverTextKeywords
        case "movementPadDesign": .settingsMovementPadDesignKeywords
        case "scriptEditorDesign": .settingsScriptEditorDesignKeywords
        case "movementPadSide": .settingsMovementPadSideKeywords
        default: nil
        }
    }

    /// The label of the option `choice`, by its raw value, of the choice row `id`.
    static func choiceLabel(_ id: String, _ choice: String) -> LocalizedStringResource? {
        switch (id, choice) {
        case ("blankLinesBehaviour", "SHOW"): .settingsBlankLinesShow
        case ("blankLinesBehaviour", "HIDE"): .settingsBlankLinesHide
        case ("blankLinesBehaviour", "SPACE"): .settingsBlankLinesSpace
        case ("caretShortcut", "NONE"): .settingsCaretKeyNone
        case ("caretShortcut", "TAB"): .settingsCaretKeyTab
        case ("caretShortcut", "CTRL_TAB"): .settingsCaretKeyCtrlTab
        case ("caretShortcut", "F6"): .settingsCaretKeyF6
        case ("showSentText", "SCRIPT"): .settingsSentTextScript
        case ("showSentText", "ALWAYS"): .settingsSentTextAlways
        case ("showSentText", "NEVER"): .settingsSentTextNever
        case ("mapPlayerRoomStyle", "ORIGINAL"): .settingsMapPlayerRoomOriginal
        case ("mapPlayerRoomStyle", "RED_RING"): .settingsMapPlayerRoomRedRing
        case ("mapPlayerRoomStyle", "BLUE_YELLOW_RING"): .settingsMapPlayerRoomBlueYellowRing
        case ("mapPlayerRoomStyle", "CUSTOM_RING"): .settingsMapPlayerRoomCustomRing
        case ("logFileNameFormat", "DATE_AND_TIME"): .settingsLogNameDateAndTime
        case ("logFileNameFormat", "DATE_T_TIME"): .settingsLogNameDateTTime
        case ("logFileNameFormat", "DAY"): .settingsLogNameDay
        case ("logFileNameFormat", "MONTH"): .settingsLogNameMonth
        case ("logFileNameFormat", "NAMED"): .settingsLogNameNamed
        case ("movementPadDesign", "CURRENT"): .settingsMovementPadCurrent
        case ("movementPadDesign", "THUMB"): .settingsMovementPadThumb
        case ("movementPadDesign", "SWIPE"): .settingsMovementPadSwipe
        case ("movementPadDesign", "EXITS"): .settingsMovementPadExits
        case ("movementPadSide", "LEFT"): .settingsMovementPadLeft
        case ("movementPadSide", "RIGHT"): .settingsMovementPadRight
        case ("scriptEditorDesign", "CURRENT"): .settingsScriptEditorCurrent
        case ("scriptEditorDesign", "WORKBENCH"): .settingsScriptEditorWorkbench
        case ("scriptEditorDesign", "ONE_PAGE"): .settingsScriptEditorOnePage
        case ("scriptEditorDesign", "RECIPES"): .settingsScriptEditorRecipes
        default: nil
        }
    }

    /// What the option `choice` of the choice row `id` is like, for the rows whose options say.
    static func choiceHint(_ id: String, _ choice: String) -> LocalizedStringResource? {
        switch (id, choice) {
        case ("movementPadDesign", "CURRENT"): .settingsMovementPadCurrentHint
        case ("movementPadDesign", "THUMB"): .settingsMovementPadThumbHint
        case ("movementPadDesign", "SWIPE"): .settingsMovementPadSwipeHint
        case ("movementPadDesign", "EXITS"): .settingsMovementPadExitsHint
        case ("scriptEditorDesign", "CURRENT"): .settingsScriptEditorCurrentHint
        case ("scriptEditorDesign", "WORKBENCH"): .settingsScriptEditorWorkbenchHint
        case ("scriptEditorDesign", "ONE_PAGE"): .settingsScriptEditorOnePageHint
        case ("scriptEditorDesign", "RECIPES"): .settingsScriptEditorRecipesHint
        default: nil
        }
    }

    /// The number row `id`'s value, `value`.
    static func value(_ id: String, _ value: Int) -> LocalizedStringResource? {
        switch id {
        case "consoleBufferSize": .settingsConsoleBufferValue(value)
        case "undoServerWrapWidth": .settingsUndoWrapWidthValue(value)
        case "mapRoomSize": .settingsMapSizeValue(value)
        case "mapExitSize": .settingsMapSizeValue(value)
        case "mapRoomBorderSize": .settingsMapSizeValue(value)
        case "mapPlayerRoomOuterDiameter": .settingsMapPercentValue(value)
        case "mapPlayerRoomInnerDiameter": .settingsMapPercentValue(value)
        case "textSizeSp": .settingsTextSizeValue(value)
        default: nil
        }
    }

    /// What an action row's button says.
    static func button(_ action: SettingsAction) -> LocalizedStringResource {
        switch action {
        case .clearBorders: .settingsBordersClearButton
        case .clearStoredMedia: .settingsClearMediaButton
        }
    }

    /// Desktop Mudlet's name for the encoding `name`, as its preferences list it; nil for one a newer Mudlet added.
    static func encoding(_ name: String) -> LocalizedStringResource? {
        switch name {
        case "ASCII": .settingsEncodingAscii
        case "UTF-8": .settingsEncodingUtf8
        case "EUC-KR": .settingsEncodingEucKr
        case "SHIFT_JIS": .settingsEncodingShiftJis
        case "EUC-JP": .settingsEncodingEucJp
        case "GBK": .settingsEncodingGbk
        case "GB18030": .settingsEncodingGb18030
        case "BIG5": .settingsEncodingBig5
        case "BIG5-HKSCS": .settingsEncodingBig5Hkscs
        case "ISO 8859-1": .settingsEncodingIso88591
        case "CP1162": .settingsEncodingCp1162
        case "CP437": .settingsEncodingCp437
        case "CP667": .settingsEncodingCp667
        case "CP737": .settingsEncodingCp737
        case "CP850": .settingsEncodingCp850
        case "CP866": .settingsEncodingCp866
        case "CP869": .settingsEncodingCp869
        case "ISO 8859-10": .settingsEncodingIso885910
        case "ISO 8859-11": .settingsEncodingIso885911
        case "ISO 8859-13": .settingsEncodingIso885913
        case "ISO 8859-14": .settingsEncodingIso885914
        case "ISO 8859-15": .settingsEncodingIso885915
        case "ISO 8859-16": .settingsEncodingIso885916
        case "ISO 8859-2": .settingsEncodingIso88592
        case "ISO 8859-3": .settingsEncodingIso88593
        case "ISO 8859-4": .settingsEncodingIso88594
        case "ISO 8859-5": .settingsEncodingIso88595
        case "ISO 8859-6": .settingsEncodingIso88596
        case "ISO 8859-7": .settingsEncodingIso88597
        case "ISO 8859-8": .settingsEncodingIso88598
        case "ISO 8859-9": .settingsEncodingIso88599
        case "KOI8-R": .settingsEncodingKoi8R
        case "KOI8-U": .settingsEncodingKoi8U
        case "MACINTOSH": .settingsEncodingMacintosh
        case "MEDIEVIA": .settingsEncodingMedievia
        case "WINDOWS-1250": .settingsEncodingWindows1250
        case "WINDOWS-1251": .settingsEncodingWindows1251
        case "WINDOWS-1252": .settingsEncodingWindows1252
        case "WINDOWS-1253": .settingsEncodingWindows1253
        case "WINDOWS-1254": .settingsEncodingWindows1254
        case "WINDOWS-1255": .settingsEncodingWindows1255
        case "WINDOWS-1256": .settingsEncodingWindows1256
        case "WINDOWS-1257": .settingsEncodingWindows1257
        case "WINDOWS-1258": .settingsEncodingWindows1258
        default: nil
        }
    }

    /// The page's title.
    static func title(_ page: SettingsPage) -> LocalizedStringResource {
        switch page {
        case .display: .settingsDisplay
        case .colours: .settingsColours
        case .map: .settingsMap
        case .accessibility: .settingsAccessibility
        case .input: .settingsInput
        case .connection: .settingsConnection
        case .sound: .settingsSound
        case .security: .settingsSecurity
        case .logging: .settingsLogging
        case .advanced: .settingsAdvanced
        case .appearance: .settingsAppearance
        case .screenReader: .settingsScreenReader
        case .notifications: .settingsNotifications
        }
    }

    /// What the page holds, under its title in the list of pages.
    static func summary(_ page: SettingsPage) -> LocalizedStringResource {
        switch page {
        case .display: .settingsDisplaySummary
        case .colours: .settingsColoursSummary
        case .map: .settingsMapSummary
        case .accessibility: .settingsAccessibilitySummary
        case .input: .settingsInputSummary
        case .connection: .settingsConnectionSummary
        case .sound: .settingsSoundSummary
        case .security: .settingsSecuritySummary
        case .logging: .settingsLoggingSummary
        case .advanced: .settingsAdvancedSummary
        case .appearance: .settingsAppearanceSummary
        case .screenReader: .settingsScreenReaderSummary
        case .notifications: .settingsNotificationsSummary
        }
    }

    /// The SF Symbol beside the page's title.
    static func symbol(_ page: SettingsPage) -> String {
        switch page {
        case .display: "textformat.size"
        case .colours: "paintpalette"
        case .map: "map"
        case .accessibility: "accessibility"
        case .input: "keyboard"
        case .connection: "network"
        case .sound: "speaker.wave.2"
        case .security: "lock.shield"
        case .logging: "doc.text"
        case .advanced: "slider.horizontal.3"
        case .appearance: "paintbrush"
        case .screenReader: "hand.point.up.braille"
        case .notifications: "bell.badge"
        }
    }
}
