//
//  quickboardApp.swift
//  quickboard
//
//  Created by Leo on 21/11/26.
//

import SwiftUI

@main
struct quickboardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

       var body: some Scene {
           // The menu bar item and its popup are created in AppDelegate, because SwiftUI's
           // MenuBarExtra can't react to a right-click. SwiftUI still needs one scene.
           Settings { EmptyView() }
       }
}
