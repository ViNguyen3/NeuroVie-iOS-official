import SwiftUI

// Phase 3A: prove the native renderer in the official app before downloading models.
struct TopFragmentKotlin: View {
    let arguments: AvatarLaunchArguments?
    @State private var testHaru = false

    private var bundledModel: String? {
        guard let name = arguments?.model, arguments?.assetModel == true,
              !name.isEmpty, !name.contains("/"), name != ".", name != "..",
              let root = Bundle.main.resourceURL else { return nil }
        let json = root.appendingPathComponent("Res/Resources/\(name)/\(name).model3.json")
        return FileManager.default.fileExists(atPath: json.path) ? name : nil
    }

    var body: some View {
        if let name = bundledModel {
            Live2DPreviewView(modelName: name)
        } else if testHaru {
            VStack(spacing: 0) {
                Text("Haru — renderer test only").font(.caption).padding(4)
                Live2DPreviewView(modelName: "Haru")
            }
        } else {
            VStack(spacing: 12) {
                Text(arguments?.name ?? "Character").font(.headline)
                Text("Selected model files are not bundled yet.").foregroundStyle(.secondary)
                #if DEBUG
                Button("Test Live2D with Haru") { testHaru = true }
                #endif
            }.padding()
        }
    }
}
