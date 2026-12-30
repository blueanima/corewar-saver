#ifndef COREWAR_CRT_PASS_H
#define COREWAR_CRT_PASS_H

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

/* Single-pass Metal phosphor optic: persistence accumulation, glass
   curvature, chromatic aberration, bloom, scanline / grille and vignette. */
@interface CWCRTPass : NSObject
- (instancetype)initWithWidth:(int)w height:(int)h;
- (void)feedCGImage:(CGImageRef)img decay:(float)decay;
- (CGImageRef)currentDisplayImage;  /* retained; caller releases */
@end

#endif
