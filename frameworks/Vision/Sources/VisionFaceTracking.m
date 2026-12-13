// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Face tracking requests Photo Booth's face effects run on every camera frame: VNSequenceRequestHandler (macOS 10.13)
// and the private VNTrackLegacyFaceCoreObjectRequest (a VNTrackingRequest set up with initWithDetectedObjectObservation:,
// setFaceCoreKalmanFilter:, setFaceCoreMinFaceSize:, setTrackingLevel:, setRevision:error:). Reef has no face
// detector: the requests complete without error and find no face, which Photo Booth handles as a frame without faces
// (the class was missing, so building the request array raised and stopped Photo Booth when Effects were shown).
// Documented stub, off by default: REEF_VISION_CENTRED_FACE=1 makes the tracking request report one face in the
// middle of every frame (no detection is done), so the face effects (Space Alien, Bug Out, ...) have a face to work
// on with a still camera picture. Photo Booth reads each result's private -legacyFaceCore object: faceBoundingBox,
// leftEye, rightEye, mouth (image pixels, read by PBFace -updateWithVisionResult:imageSize:time:, which divides
// them by the frame size), trackID and trackDuration.

#import <Foundation/Foundation.h>
#import <CoreImage/CoreImage.h>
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

// The face of REEF_VISION_CENTRED_FACE, in Core Image coordinates (origin at the bottom left) of the frame.
@interface ReefCentredFace : NSObject
@property (nonatomic) CGRect faceBoundingBox;
@property (nonatomic) CGPoint leftEye, rightEye, mouth;
@property (nonatomic) NSInteger trackID, trackDuration;
@end
@implementation ReefCentredFace
@end

@interface ReefCentredFaceObservation : VNDetectedObjectObservation
@property (nonatomic, strong) ReefCentredFace *legacyFaceCore;
@end
@implementation ReefCentredFaceObservation
@end

static NSArray *ReefCentredFaceResults(CGRect extent)
{
    static NSInteger frames;
    if (CGRectIsEmpty(extent) || CGRectIsInfinite(extent)) return @[];
    CGFloat h = extent.size.height * 0.42, w = h * 0.78;
    CGFloat cx = CGRectGetMidX(extent), cy = CGRectGetMidY(extent);
    ReefCentredFace *face = [ReefCentredFace new];
    face.faceBoundingBox = CGRectMake(cx - w / 2, cy - h / 2, w, h);
    face.leftEye = CGPointMake(cx - w * 0.2, cy + h * 0.12);
    face.rightEye = CGPointMake(cx + w * 0.2, cy + h * 0.12);
    face.mouth = CGPointMake(cx, cy - h * 0.25);
    face.trackID = 1;
    face.trackDuration = ++frames;
    ReefCentredFaceObservation *observation = [ReefCentredFaceObservation new];
    observation.legacyFaceCore = face;
    return @[ observation ];
}

static BOOL ReefCentredFaceOn(void)
{
    static int on = -1;
    if (on < 0) on = getenv("REEF_VISION_CENTRED_FACE") && atoi(getenv("REEF_VISION_CENTRED_FACE")) > 0;
    return on;
}

@implementation VNTrackLegacyFaceCoreObjectRequest {
    VNDetectedObjectObservation *_reefInput;
    NSArray *_reefResults;
}
- (void)reefSetResults:(NSArray *)results { _reefResults = results; }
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
- (NSArray *)results { return _reefResults ?: @[]; }
@end

@implementation VNSequenceRequestHandler
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests onCIImage:(CIImage *)image error:(NSError **)error
{
    if (error) *error = nil;
    if (ReefCentredFaceOn())
        for (VNRequest *request in requests)
            if ([request isKindOfClass:[VNTrackLegacyFaceCoreObjectRequest class]])
                [(VNTrackLegacyFaceCoreObjectRequest *)request reefSetResults:ReefCentredFaceResults(image.extent)];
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
