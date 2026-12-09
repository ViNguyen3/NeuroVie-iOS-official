//
//  Live2DPreviewView.swift
//  NeuroVie
//
//  Created by Vi Nguyen on 8/3/26.
//


import SwiftUI

// A one-shot event, not persistent emotion state. Phase 4 can emit these same events.
struct Live2DReaction {
    enum Group: String, CaseIterable { case idle = "Idle", tapBody = "TapBody", happy = "Happy", sad = "Sad", angry = "Angry" }
    enum Mode: Int, CaseIterable { case automatic = 0, motion = 1, expression = 2 }
    let id = UUID()
    let group: Group
    let mode: Mode
}

struct Live2DPreviewView: UIViewControllerRepresentable {
    final class Coordinator { var lastReaction: UUID? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    let reaction: Live2DReaction?
    let modelName: String
    let localModelPath: String?

    init(modelName: String, localModelPath: String? = nil, reaction: Live2DReaction? = nil) {
        self.reaction = reaction
        self.modelName = modelName
        self.localModelPath = localModelPath
    }

    func makeUIViewController(context: Context) -> Live2DHostViewController {
        context.coordinator.lastReaction = reaction?.id
        let controller = Live2DHostViewController()
        controller.modelName = modelName
        controller.localModelPath = localModelPath
        return controller
    }

    func updateUIViewController(_ uiViewController: Live2DHostViewController, context: Context) {
        if uiViewController.modelName != modelName ||
            uiViewController.localModelPath != localModelPath {

            uiViewController.modelName = modelName
            uiViewController.localModelPath = localModelPath
            uiViewController.loadModelNamed(modelName, localPath: localModelPath)
            // Never apply an old model's event to a newly selected character.
            context.coordinator.lastReaction = reaction?.id
            return
        }
        if let reaction, context.coordinator.lastReaction != reaction.id {
            context.coordinator.lastReaction = reaction.id
            uiViewController.playReaction(group: reaction.group.rawValue, mode: reaction.mode.rawValue)
        }
    }
}
