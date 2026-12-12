// MLArrayBatchProvider: a batch of feature providers held in an array (GarageBand's MAMachineLearning links the class).
#import <Foundation/Foundation.h>

@interface MLArrayBatchProvider : NSObject
@property (readonly, nonatomic) NSArray *array;
@end

@implementation MLArrayBatchProvider
- (instancetype)initWithFeatureProviderArray:(NSArray *)array {
    if ((self = [super init])) _array = [array copy] ?: @[];
    return self;
}
- (instancetype)initWithDictionary:(NSDictionary *)dictionary error:(NSError **)error {
    if (error) *error = [NSError errorWithDomain:@"com.apple.CoreML" code:0 userInfo:@{NSLocalizedDescriptionKey: @"Core ML is not available"}];
    return nil;
}
- (NSInteger)count { return (NSInteger)_array.count; }
- (id)featuresAtIndex:(NSInteger)index { return index >= 0 && (NSUInteger)index < _array.count ? _array[index] : nil; }
@end
