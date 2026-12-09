//
//  Live2DHostViewController.h
//  NeuroVie
//
//  Created by Vi Nguyen on 8/3/26.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface Live2DHostViewController : UIViewController

@property (nonatomic, copy, nullable) NSString *modelName;
@property (nonatomic, copy, nullable) NSString *localModelPath;


- (void)loadModelNamed:(NSString *)modelName; 
- (void)loadModelNamed:(NSString *)modelName localPath:(nullable NSString *)localPath;

@end

NS_ASSUME_NONNULL_END
