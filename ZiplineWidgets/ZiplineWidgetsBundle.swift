//
//  ZiplineWidgetsBundle.swift
//  ZiplineWidgets
//

import SwiftUI
import WidgetKit

@main
struct ZiplineWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ZiplineLiveActivity()
        ZiplineDailyWidget()
        ZiplineQuickPlayWidget()
        ZiplineStatsArenaWidget()
    }
}
