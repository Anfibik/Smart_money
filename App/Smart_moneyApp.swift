//
//  Smart_moneyApp.swift
//  Smart_money
//
//  Created by Filobokov Andrii on 14.02.2026.
//

import SwiftUI

@main
struct Smart_moneyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.locale, AppLocale.dates)
                .preferredColorScheme(.dark)
                .tint(AppTheme.accent)
        }
    }
}
