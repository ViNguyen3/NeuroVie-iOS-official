//
//  Live2DPreviewView.swift
//  NeuroVie
//
//  Created by Vi Nguyen on 8/3/26.
//


import SwiftUI

struct Live2DPreviewView: UIViewControllerRepresentable {
    let modelName: String
    let localModelPath: String?

    init(modelName: String, localModelPath: String? = nil) {
        self.modelName = modelName
        self.localModelPath = localModelPath
    }

    func makeUIViewController(context: Context) -> Live2DHostViewController {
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
        }
    }
}
