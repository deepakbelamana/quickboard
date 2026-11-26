//
//  quickboardApp.swift
//  quickboard
//
//  Created by Leo on 21/11/26.
//

import SwiftUI

@main
struct quickboardApp: App {
    @StateObject private var store = ClipboardStore()

    var body: some Scene {
        MenuBarExtra("Clipboard", systemImage: "doc.on.clipboard") {
            ContentView()
                .environmentObject(store)
        }
        .menuBarExtraStyle(.window)
    }
}
