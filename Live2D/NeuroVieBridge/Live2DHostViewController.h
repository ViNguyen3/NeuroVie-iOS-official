//
//  Live2DHostViewController.h
//  NeuroVie
//
//  Created by Vi Nguyen on 8/3/26.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface Live2DHostViewController : UIViewController

// Set before view loading. Normal character screens default to NO.
@property (nonatomic, assign) BOOL neuroVieTransparentBackground;

@property (nonatomic, copy, nullable) NSString *modelName;
@property (nonatomic, copy, nullable) NSString *localModelPath;


- (void)loadModelNamed:(NSString *)modelName; 
- (void)loadModelNamed:(NSString *)modelName localPath:(nullable NSString *)localPath;

// mode: 0 = Android 50/50, 1 = motion only, 2 = expression only.
- (void)playReactionGroup:(NSString *)group mode:(NSInteger)mode NS_SWIFT_NAME(playReaction(group:mode:));

// Main-thread speech animation input, 0...1.
- (void)setSpeechMouthLevel:(float)level active:(BOOL)active NS_SWIFT_NAME(setSpeechMouthLevel(_:active:));

@end

NS_ASSUME_NONNULL_END
