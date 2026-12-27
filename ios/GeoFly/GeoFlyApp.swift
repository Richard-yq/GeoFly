import SwiftUI

@main
struct GeoFlyApp: App {
    @State private var model = FlyModel()
    @Environment(\.scenePhase) private var scene

    var body: some Scene {
        WindowGroup {
            MapScreen(model: model)
                .sheet(isPresented: $model.showSetup) { SetupSheet(model: model, engine: model.engine) }
        }
        .onChange(of: scene) { model.sceneChanged(scene) }
    }
}
