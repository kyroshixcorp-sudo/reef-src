// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Face tracking requests Photo Booth's face effects run on every camera frame: VNSequenceRequestHandler (macOS 10.13)
// and the private VNTrackLegacyFaceCoreObjectRequest (a VNTrackingRequest set up with initWithDetectedObjectObservation:,
// setFaceCoreKalmanFilter:, setFaceCoreMinFaceSize:, setTrackingLevel:, setRevision:error:). Reef has no face
// detector: the requests complete without error and find no face, which Photo Booth handles as a frame without faces
// (the class was missing, so building the request array raised and stopped Photo Booth when Effects were shown).

#import <Foundation/Foundation.h>
#import <Vision/Vision.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface VNTrackLegacyFaceCoreObjectRequest : VNTrackingRequest
@property (nonatomic) float faceCoreKalmanFilter;
@property (nonatomic, copy) NSNumber *faceCoreMinFaceSize;
@end

// VNTrackingRequest (macOS 10.13) is not in Reef's Vision either: the base of the tracking requests.
@implementation VNTrackingRequest
@end

static id ReefSuperInit(id self, Class cls)
{
    struct objc_super sup = {self, class_getSuperclass(cls)};
    return ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, @selector(init));
}

@implementation VNTrackLegacyFaceCoreObjectRequest {
    VNDetectedObjectObservation *_reefInput;
}
- (instancetype)initWithDetectedObjectObservation:(VNDetectedObjectObservation *)observation
{
    if ((self = ReefSuperInit(self, [VNTrackLegacyFaceCoreObjectRequest class]))) _reefInput = observation;
    return self;
}
- (instancetype)initWithDetectedObjectObservation:(VNDetectedObjectObservation *)observation
                                completionHandler:(VNRequestCompletionHandler)handler
{
    return [self initWithDetectedObjectObservation:observation];
}
- (VNDetectedObjectObservation *)inputObservation { return _reefInput; }
- (void)setInputObservation:(VNDetectedObjectObservation *)observation { _reefInput = observation; }
- (VNRequestTrackingLevel)trackingLevel { return VNRequestTrackingLevelFast; }
- (void)setTrackingLevel:(VNRequestTrackingLevel)level {}
- (BOOL)isLastFrame { return NO; }
- (void)setLastFrame:(BOOL)last {}
- (BOOL)setRevision:(NSUInteger)revision error:(NSError **)error { return YES; }
- (NSArray *)results { return @[]; }
@end

@implementation VNSequenceRequestHandler
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests onCIImage:(CIImage *)image error:(NSError **)error
{
    if (error) *error = nil;
    return YES;
}
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests onCVPixelBuffer:(CVPixelBufferRef)buffer error:(NSError **)error
{
    if (error) *error = nil;
    return YES;
}
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests onCGImage:(CGImageRef)image error:(NSError **)error
{
    if (error) *error = nil;
    return YES;
}
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests onCVPixelBuffer:(CVPixelBufferRef)buffer
            orientation:(CGImagePropertyOrientation)orientation error:(NSError **)error
{
    return [self performRequests:requests onCVPixelBuffer:buffer error:error];
}
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests onCGImage:(CGImageRef)image
            orientation:(CGImagePropertyOrientation)orientation error:(NSError **)error
{
    return [self performRequests:requests onCGImage:image error:error];
}
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests onCIImage:(CIImage *)image
            orientation:(CGImagePropertyOrientation)orientation error:(NSError **)error
{
    return [self performRequests:requests onCIImage:image error:error];
}
@end
