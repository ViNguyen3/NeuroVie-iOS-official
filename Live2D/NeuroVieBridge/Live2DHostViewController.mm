//
//  Live2DHostViewController.mm
//  NeuroVie
//
//  Created by Vi Nguyen on 8/3/26.
//

#import "Live2DHostViewController.h"
#import "ViewController.h"
#import "LAppLive2DManager.h"

@interface Live2DHostViewController ()

@property (nonatomic, strong) ViewController *live2DViewController;
@property (nonatomic, assign) BOOL didStartLive2D;

@end 

@implementation Live2DHostViewController {
    ViewController *_live2DViewController;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    
    self.live2DViewController = [[ViewController alloc] init];
    
    [self addChildViewController:self.live2DViewController];
    self.live2DViewController.view.frame = self.view.bounds;
    self.live2DViewController.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.live2DViewController.view];
    [self.live2DViewController didMoveToParentViewController:self];

    self.didStartLive2D = YES;
    
    NSString *nameToLoad = self.modelName.length > 0 ? self.modelName : @"Haru";
    [self loadModelNamed:nameToLoad localPath:self.localModelPath];
}

- (void)loadModelNamed:(NSString *)modelName
{
    
    [self loadModelNamed:modelName localPath:nil];
//    if (modelName == nil || modelName.length == 0)
//    {
//        modelName = @"Haru";
//    }
//    
//    if (!self.didStartLive2D)
//    {
//        self.modelName = modelName;
//        return;
//    }
//    
//    NSLog(@"[Live2DHost] Loading model name from Swift: %@", modelName);
//    
//    [[LAppLive2DManager getInstance] changeSceneByModelNameOrDefault:modelName];
}

- (void)loadModelNamed:(NSString *)modelName localPath:(nullable NSString *)localPath
{
    if (modelName == nil || modelName.length == 0)
    {
        modelName = @"Haru";
    }

    self.modelName = modelName;
    self.localModelPath = localPath;

    if (!self.didStartLive2D)
    {
        return;
    }

    if (localPath != nil && localPath.length > 0)
    {
        NSLog(@"[Live2DHost] Loading local Live2D model: %@", localPath);
        [[LAppLive2DManager getInstance] changeSceneByModelFolderPath:localPath];
        return;
    }

    NSLog(@"[Live2DHost] Loading bundled Live2D model: %@", modelName);
    [[LAppLive2DManager getInstance] changeSceneByModelNameOrDefault:modelName];
}

@end
