#import "corona_macos.h"

#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <os/lock.h>

// ── Thread-Safe UI Event Queue (AppKit Main Thread -> Blood Controller) ─────

typedef struct {
    int32_t kind;
    uint8_t flag;
} CoronaUiEvent;

#define UI_QUEUE_CAP 64

static os_unfair_lock g_ui_lock = OS_UNFAIR_LOCK_INIT;
static CoronaUiEvent g_ui_queue[UI_QUEUE_CAP];
static size_t g_ui_head = 0;
static size_t g_ui_tail = 0;

static void ui_push_event(int32_t kind, uint8_t flag) {
    os_unfair_lock_lock(&g_ui_lock);
    size_t next = (g_ui_tail + 1) % UI_QUEUE_CAP;
    if (next != g_ui_head) {
        g_ui_queue[g_ui_tail].kind = kind;
        g_ui_queue[g_ui_tail].flag = flag;
        g_ui_tail = next;
    }
    os_unfair_lock_unlock(&g_ui_lock);
}

// ── Vector Crown Icons (Matching Swift CrownIcon.swift 1:1) ─────────────────

static NSImage *corona_menu_bar_crown(BOOL dimmed) {
    NSSize size = NSMakeSize(18.0, 18.0);
    NSImage *image = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect rect) {
        CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
        if (ctx == NULL) return NO;
        CGFloat s = rect.size.width;
        CGFloat alpha = dimmed ? 0.45 : 1.0;

        CGContextSetAllowsAntialiasing(ctx, true);
        CGContextSetFillColorWithColor(ctx, [[NSColor labelColor] colorWithAlphaComponent:alpha].CGColor);

        CGMutablePathRef crown = CGPathCreateMutable();
        CGFloat baseY = s * 0.34;
        CGFloat leftBaseX = s * 0.16;
        CGFloat rightBaseX = s * 0.84;
        CGPathMoveToPoint(crown, NULL, leftBaseX, baseY);
        CGPathAddLineToPoint(crown, NULL, s * 0.08, s * 0.82);
        CGPathAddLineToPoint(crown, NULL, s * 0.34, s * 0.56);
        CGPathAddLineToPoint(crown, NULL, s * 0.50, s * 0.88);
        CGPathAddLineToPoint(crown, NULL, s * 0.66, s * 0.56);
        CGPathAddLineToPoint(crown, NULL, s * 0.92, s * 0.82);
        CGPathAddLineToPoint(crown, NULL, rightBaseX, baseY);
        CGPathCloseSubpath(crown);

        CGContextAddPath(ctx, crown);
        CGContextFillPath(ctx);
        CGPathRelease(crown);

        CGFloat barH = s * 0.125;
        CGFloat barY = s * 0.14;
        CGRect barRect = CGRectMake(leftBaseX, barY, rightBaseX - leftBaseX, barH);
        CGPathRef barPath = CGPathCreateWithRoundedRect(barRect, barH * 0.45, barH * 0.45, NULL);
        CGContextAddPath(ctx, barPath);
        CGContextFillPath(ctx);
        CGPathRelease(barPath);
        return YES;
    }];
    image.template = YES;
    return image;
}

static NSImage *corona_brand_mark(CGFloat points) {
    NSSize size = NSMakeSize(points, points);
    NSImage *image = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect rect) {
        CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
        if (ctx == NULL) return NO;
        CGFloat s = rect.size.width;
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextSetAllowsAntialiasing(ctx, true);
        CGContextSetShouldAntialias(ctx, true);

        CGRect bgRect = CGRectMake(0.5, 0.5, s - 1.0, s - 1.0);
        CGFloat radius = bgRect.size.width * 0.23;
        CGPathRef square = CGPathCreateWithRoundedRect(bgRect, radius, radius, NULL);

        CGContextSaveGState(ctx);
        CGContextAddPath(ctx, square);
        CGContextClip(ctx);

        CGFloat comps[] = {
            1.00, 0.62, 0.34, 1.0,
            0.96, 0.24, 0.52, 1.0,
            0.66, 0.16, 0.86, 1.0,
            0.36, 0.14, 0.96, 1.0,
            0.25, 0.38, 0.96, 1.0,
        };
        CGFloat locs[] = {0.0, 0.28, 0.56, 0.82, 1.0};
        CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 5);
        CGContextDrawLinearGradient(
            ctx, grad,
            CGPointMake(s * 0.46, s),
            CGPointMake(s * 0.54, 0.0),
            kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation
        );
        CGGradientRelease(grad);

        // Crown
        CGMutablePathRef crown = CGPathCreateMutable();
        CGFloat baseY = s * 0.36;
        CGFloat leftBaseX = s * 0.26;
        CGFloat rightBaseX = s * 0.74;
        CGPathMoveToPoint(crown, NULL, leftBaseX, baseY);
        CGPathAddLineToPoint(crown, NULL, s * 0.20, s * 0.71);
        CGPathAddLineToPoint(crown, NULL, s * 0.39, s * 0.52);
        CGPathAddLineToPoint(crown, NULL, s * 0.50, s * 0.75);
        CGPathAddLineToPoint(crown, NULL, s * 0.61, s * 0.52);
        CGPathAddLineToPoint(crown, NULL, s * 0.80, s * 0.71);
        CGPathAddLineToPoint(crown, NULL, rightBaseX, baseY);
        CGPathCloseSubpath(crown);
        CGContextAddPath(ctx, crown);
        CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.97);
        CGContextFillPath(ctx);
        CGPathRelease(crown);

        CGFloat barH = s * 0.075;
        CGFloat barY = s * 0.235;
        CGRect barRect = CGRectMake(leftBaseX, barY, rightBaseX - leftBaseX, barH);
        CGPathRef bar = CGPathCreateWithRoundedRect(barRect, barH * 0.45, barH * 0.45, NULL);
        CGContextAddPath(ctx, bar);
        CGContextSetRGBFillColor(ctx, 0.94, 0.90, 1.0, 0.72);
        CGContextFillPath(ctx);
        CGPathRelease(bar);

        CGContextRestoreGState(ctx);
        CGContextAddPath(ctx, square);
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.24);
        CGContextSetLineWidth(ctx, 0.75);
        CGContextStrokePath(ctx);

        CGPathRelease(square);
        CGColorSpaceRelease(cs);
        return YES;
    }];
    image.template = NO;
    return image;
}

// ── Lid Angle Gauge View ────────────────────────────────────────────────────

@interface CoronaGaugeView : NSView
@property (nonatomic, assign) double angle;
@property (nonatomic, assign) double threshold;
@end

@implementation CoronaGaugeView
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat maxAngle = 135.0;
    CGFloat progress = (CGFloat)fmin(fmax(self.angle / maxAngle, 0.0), 1.0);
    CGFloat thresholdX = (CGFloat)fmin(fmax(self.threshold / maxAngle, 0.0), 1.0) * w;
    BOOL isBelow = self.angle < self.threshold;

    NSBezierPath *track = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0, (h - 5.0) / 2.0, w, 5.0)
                                                          xRadius:2.5
                                                          yRadius:2.5];
    [[[NSColor labelColor] colorWithAlphaComponent:0.11] setFill];
    [track fill];

    CGFloat fillW = fmax(5.0, w * progress);
    NSBezierPath *fill = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0, (h - 5.0) / 2.0, fillW, 5.0)
                                                         xRadius:2.5
                                                         yRadius:2.5];
    [(isBelow ? [NSColor systemOrangeColor] : [NSColor controlAccentColor]) setFill];
    [fill fill];

    NSBezierPath *tick = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(thresholdX - 0.75, (h - 9.0) / 2.0, 1.5, 9.0)
                                                         xRadius:0.75
                                                         yRadius:0.75];
    [[[NSColor labelColor] colorWithAlphaComponent:0.45] setFill];
    [tick fill];
}
@end

// ── Native AppKit Popover Controller ────────────────────────────────────────

@interface CoronaPopoverController : NSViewController
@property (nonatomic, strong) NSDictionary *state;
@property (nonatomic, assign) BOOL showingSettings;
@property (nonatomic, assign) BOOL confirmingQuit;
@property (nonatomic, strong) NSStackView *rootStack;
- (void)applyState:(NSDictionary *)state;
@end

@implementation CoronaPopoverController

- (void)loadView {
    NSView *container = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 312, 340)];
    self.view = container;
    [self rebuildUI];
}

- (void)applyState:(NSDictionary *)state {
    self.state = state;
    [self rebuildUI];
}

- (NSTextField *)makeLabel:(NSString *)text font:(NSFont *)font color:(NSColor *)color {
    NSTextField *tf = [NSTextField labelWithString:(text ?: @"")];
    tf.font = font;
    tf.textColor = color;
    tf.lineBreakMode = NSLineBreakByTruncatingTail;
    return tf;
}

- (NSColor *)phaseColor:(NSString *)phase {
    if ([phase isEqualToString:@"Local"]) return [NSColor systemGreenColor];
    if ([phase isEqualToString:@"Running in cloud"]) return [NSColor systemBlueColor];
    if ([phase isEqualToString:@"Attention needed"]) return [NSColor systemRedColor];
    return [NSColor systemOrangeColor];
}

- (NSColor *)vmStatusColor:(NSString *)status {
    if ([status isEqualToString:@"running"]) return [NSColor systemBlueColor];
    if ([status isEqualToString:@"standby"]) return [NSColor systemOrangeColor];
    if ([status isEqualToString:@"hibernated"]) return [[NSColor secondaryLabelColor] colorWithAlphaComponent:0.6];
    return [[NSColor systemRedColor] colorWithAlphaComponent:0.8];
}

- (NSView *)makeDot:(NSColor *)color size:(CGFloat)sz {
    NSView *dot = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, sz, sz)];
    dot.wantsLayer = YES;
    dot.layer.backgroundColor = color.CGColor;
    dot.layer.cornerRadius = sz / 2.0;
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [dot.widthAnchor constraintEqualToConstant:sz],
        [dot.heightAnchor constraintEqualToConstant:sz],
    ]];
    return dot;
}

- (NSView *)makeCardWithContent:(NSView *)content {
    NSView *card = [[NSView alloc] init];
    card.wantsLayer = YES;
    card.layer.cornerRadius = 10.0;
    card.layer.backgroundColor = [[NSColor labelColor] colorWithAlphaComponent:0.045].CGColor;
    card.layer.borderColor = [[NSColor labelColor] colorWithAlphaComponent:0.07].CGColor;
    card.layer.borderWidth = 0.75;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:card.topAnchor constant:11],
        [content.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-11],
        [content.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:11],
        [content.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-11],
    ]];
    return card;
}

- (NSView *)makeSpacer {
    NSView *sp = [[NSView alloc] init];
    [sp setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return sp;
}

- (NSBox *)makeDivider {
    NSBox *div = [[NSBox alloc] init];
    div.boxType = NSBoxSeparator;
    div.alphaValue = 0.45;
    return div;
}

- (void)rebuildUI {
    for (NSView *sub in [self.view.subviews copy]) {
        [sub removeFromSuperview];
    }

    NSStackView *stack = [[NSStackView alloc] init];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 12.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;

    NSDictionary *s = self.state ?: @{};
    if (self.showingSettings) {
        [self populateSettings:stack state:s];
    } else {
        [self populateMain:stack state:s];
    }

    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:14],
        [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:14],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-14],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.bottomAnchor constant:-14],
    ]];

    [self.view layoutSubtreeIfNeeded];
    NSSize fit = stack.fittingSize;
    CGFloat height = fmax(220.0, fit.height + 28.0);
    self.preferredContentSize = NSMakeSize(312.0, height);
}

- (void)populateMain:(NSStackView *)stack state:(NSDictionary *)s {
    NSString *phase = s[@"phase"] ?: @"Local";
    NSString *vmName = s[@"vmName"] ?: @"boxd-rex";
    NSString *vmStatus = s[@"vmStatus"] ?: @"checking…";
    NSString *vmSize = s[@"vmSize"] ?: @"";
    NSNumber *lidAngleNum = [s[@"lidAngle"] isKindOfClass:[NSNumber class]] ? s[@"lidAngle"] : nil;
    double closeThreshold = [s[@"closeAngleThreshold"] isKindOfClass:[NSNumber class]] ? [s[@"closeAngleThreshold"] doubleValue] : 45.0;
    BOOL autoEnabled = [s[@"autoHandoffEnabled"] boolValue];
    BOOL hasExtDisplay = [s[@"hasExternalDisplay"] boolValue];
    BOOL ignoreExt = [s[@"ignoreWithExternalDisplay"] boolValue];
    NSString *lastError = [s[@"lastError"] isKindOfClass:[NSString class]] ? s[@"lastError"] : nil;
    NSArray *localAgents = [s[@"localAgents"] isKindOfClass:[NSArray class]] ? s[@"localAgents"] : @[];
    NSArray *cloudSessions = [s[@"cloudSessions"] isKindOfClass:[NSArray class]] ? s[@"cloudSessions"] : @[];

    // Header
    NSStackView *header = [[NSStackView alloc] init];
    header.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    header.alignment = NSLayoutAttributeCenterY;
    header.spacing = 10.0;
    header.translatesAutoresizingMaskIntoConstraints = NO;

    NSImageView *brand = [NSImageView imageViewWithImage:corona_brand_mark(28.0)];
    brand.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [brand.widthAnchor constraintEqualToConstant:28],
        [brand.heightAnchor constraintEqualToConstant:28],
    ]];

    NSStackView *titles = [[NSStackView alloc] init];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = 1.0;
    [titles addArrangedSubview:[self makeLabel:@"Corona"
                                          font:[NSFont systemFontOfSize:13.5 weight:NSFontWeightSemibold]
                                         color:[NSColor labelColor]]];
    [titles addArrangedSubview:[self makeLabel:@"Rex + Boxd · Blood"
                                          font:[NSFont systemFontOfSize:11.0]
                                         color:[NSColor secondaryLabelColor]]];

    NSColor *pColor = [self phaseColor:phase];
    NSView *pill = [[NSView alloc] init];
    pill.wantsLayer = YES;
    pill.layer.backgroundColor = [pColor colorWithAlphaComponent:0.14].CGColor;
    pill.layer.cornerRadius = 10.0;
    NSStackView *pillInner = [[NSStackView alloc] init];
    pillInner.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    pillInner.alignment = NSLayoutAttributeCenterY;
    pillInner.spacing = 5.0;
    pillInner.translatesAutoresizingMaskIntoConstraints = NO;
    [pillInner addArrangedSubview:[self makeDot:pColor size:7.0]];
    [pillInner addArrangedSubview:[self makeLabel:phase
                                             font:[NSFont systemFontOfSize:11.0 weight:NSFontWeightSemibold]
                                            color:[NSColor labelColor]]];
    [pill addSubview:pillInner];
    [NSLayoutConstraint activateConstraints:@[
        [pillInner.topAnchor constraintEqualToAnchor:pill.topAnchor constant:4],
        [pillInner.bottomAnchor constraintEqualToAnchor:pill.bottomAnchor constant:-4],
        [pillInner.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor constant:9],
        [pillInner.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:-9],
    ]];

    [header addArrangedSubview:brand];
    [header addArrangedSubview:titles];
    [header addArrangedSubview:[self makeSpacer]];
    [header addArrangedSubview:pill];
    [stack addArrangedSubview:header];
    [header.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    // Telemetry card
    NSStackView *tele = [[NSStackView alloc] init];
    tele.orientation = NSUserInterfaceLayoutOrientationVertical;
    tele.alignment = NSLayoutAttributeLeading;
    tele.spacing = 8.0;

    if (lidAngleNum != nil) {
        double angle = lidAngleNum.doubleValue;
        NSStackView *angleRow = [[NSStackView alloc] init];
        angleRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        angleRow.alignment = NSLayoutAttributeCenterY;
        [angleRow addArrangedSubview:[self makeLabel:@"Lid angle"
                                                font:[NSFont systemFontOfSize:12.0]
                                               color:[NSColor secondaryLabelColor]]];
        [angleRow addArrangedSubview:[self makeSpacer]];
        NSColor *aColor = (angle < closeThreshold) ? [NSColor systemOrangeColor] : [NSColor labelColor];
        [angleRow addArrangedSubview:[self makeLabel:[NSString stringWithFormat:@"%.0f°", round(angle)]
                                                font:[NSFont monospacedSystemFontOfSize:13.0 weight:NSFontWeightSemibold]
                                               color:aColor]];
        [tele addArrangedSubview:angleRow];
        [angleRow.widthAnchor constraintEqualToAnchor:tele.widthAnchor].active = YES;

        CoronaGaugeView *gauge = [[CoronaGaugeView alloc] init];
        gauge.angle = angle;
        gauge.threshold = closeThreshold;
        gauge.translatesAutoresizingMaskIntoConstraints = NO;
        [gauge.heightAnchor constraintEqualToConstant:10.0].active = YES;
        [tele addArrangedSubview:gauge];
        [gauge.widthAnchor constraintEqualToAnchor:tele.widthAnchor].active = YES;

        NSString *hint = [NSString stringWithFormat:@"Hands over below %.0f°", closeThreshold];
        NSColor *hintColor = [NSColor tertiaryLabelColor];
        if (!autoEnabled) {
            hint = @"Auto hand-off paused";
            hintColor = [NSColor systemOrangeColor];
        } else if (hasExtDisplay && ignoreExt) {
            hint = @"Paused · external display connected";
            hintColor = [NSColor secondaryLabelColor];
        }
        [tele addArrangedSubview:[self makeLabel:hint font:[NSFont systemFontOfSize:10.5] color:hintColor]];
        NSBox *div = [self makeDivider];
        [tele addArrangedSubview:div];
        [div.widthAnchor constraintEqualToAnchor:tele.widthAnchor].active = YES;
    }

    NSStackView *vmRow = [[NSStackView alloc] init];
    vmRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    vmRow.alignment = NSLayoutAttributeCenterY;
    vmRow.spacing = 8.0;

    NSStackView *vmLeft = [[NSStackView alloc] init];
    vmLeft.orientation = NSUserInterfaceLayoutOrientationVertical;
    vmLeft.alignment = NSLayoutAttributeLeading;
    vmLeft.spacing = 1.0;
    [vmLeft addArrangedSubview:[self makeLabel:vmName
                                          font:[NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium]
                                         color:[NSColor labelColor]]];
    if (vmSize.length > 0) {
        [vmLeft addArrangedSubview:[self makeLabel:vmSize
                                              font:[NSFont systemFontOfSize:10.5]
                                             color:[NSColor tertiaryLabelColor]]];
    }

    NSStackView *vmRight = [[NSStackView alloc] init];
    vmRight.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    vmRight.alignment = NSLayoutAttributeCenterY;
    vmRight.spacing = 5.0;
    [vmRight addArrangedSubview:[self makeDot:[self vmStatusColor:vmStatus] size:6.0]];
    [vmRight addArrangedSubview:[self makeLabel:vmStatus
                                           font:[NSFont monospacedSystemFontOfSize:11.5 weight:NSFontWeightMedium]
                                          color:([vmStatus isEqualToString:@"running"] ? [NSColor labelColor] : [NSColor secondaryLabelColor])]];

    [vmRow addArrangedSubview:vmLeft];
    [vmRow addArrangedSubview:[self makeSpacer]];
    [vmRow addArrangedSubview:vmRight];
    [tele addArrangedSubview:vmRow];
    [vmRow.widthAnchor constraintEqualToAnchor:tele.widthAnchor].active = YES;

    NSView *card = [self makeCardWithContent:tele];
    [stack addArrangedSubview:card];
    [card.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    // Sessions section
    BOOL inCloud = [phase isEqualToString:@"Running in cloud"] && cloudSessions.count > 0;
    NSStackView *sessHeader = [[NSStackView alloc] init];
    sessHeader.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    [sessHeader addArrangedSubview:[self makeLabel:(inCloud ? @"Running in Cloud" : @"Local Rex Agents")
                                              font:[NSFont systemFontOfSize:11.0 weight:NSFontWeightSemibold]
                                             color:[NSColor secondaryLabelColor]]];
    [sessHeader addArrangedSubview:[self makeSpacer]];
    NSUInteger count = inCloud ? cloudSessions.count : localAgents.count;
    [sessHeader addArrangedSubview:[self makeLabel:[NSString stringWithFormat:@"%lu", (unsigned long)count]
                                              font:[NSFont monospacedSystemFontOfSize:11.0 weight:NSFontWeightRegular]
                                             color:[NSColor tertiaryLabelColor]]];
    [stack addArrangedSubview:sessHeader];
    [sessHeader.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    if (inCloud) {
        for (NSDictionary *cs in cloudSessions) {
            NSStackView *row = [[NSStackView alloc] init];
            row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
            row.alignment = NSLayoutAttributeCenterY;
            row.spacing = 8.0;
            [row addArrangedSubview:[self makeDot:[NSColor systemBlueColor] size:6.0]];
            NSStackView *info = [[NSStackView alloc] init];
            info.orientation = NSUserInterfaceLayoutOrientationVertical;
            info.alignment = NSLayoutAttributeLeading;
            info.spacing = 1.0;
            [info addArrangedSubview:[self makeLabel:(cs[@"agentName"] ?: @"Agent")
                                                font:[NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium]
                                               color:[NSColor labelColor]]];
            [info addArrangedSubview:[self makeLabel:(cs[@"folder"] ?: @"")
                                                font:[NSFont systemFontOfSize:11.0]
                                               color:[NSColor secondaryLabelColor]]];
            [row addArrangedSubview:info];
            [row addArrangedSubview:[self makeSpacer]];
            [row addArrangedSubview:[self makeLabel:vmName
                                               font:[NSFont monospacedSystemFontOfSize:10.5 weight:NSFontWeightRegular]
                                              color:[NSColor systemBlueColor]]];
            [stack addArrangedSubview:row];
            [row.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
        }
    } else if (localAgents.count == 0) {
        [stack addArrangedSubview:[self makeLabel:@"No active agent panes in local Rex."
                                             font:[NSFont systemFontOfSize:11.5]
                                            color:[NSColor tertiaryLabelColor]]];
    } else {
        for (NSDictionary *ag in localAgents) {
            BOOL busy = [ag[@"isMidTurn"] boolValue];
            NSStackView *row = [[NSStackView alloc] init];
            row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
            row.alignment = NSLayoutAttributeCenterY;
            row.spacing = 8.0;
            [row addArrangedSubview:[self makeDot:(busy ? [NSColor systemOrangeColor] : [NSColor systemGreenColor]) size:6.0]];
            NSStackView *info = [[NSStackView alloc] init];
            info.orientation = NSUserInterfaceLayoutOrientationVertical;
            info.alignment = NSLayoutAttributeLeading;
            info.spacing = 1.0;
            NSString *title = [NSString stringWithFormat:@"%@ · %@", ag[@"agentName"] ?: @"Agent", ag[@"sessionLabel"] ?: @""];
            [info addArrangedSubview:[self makeLabel:title
                                                font:[NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium]
                                               color:[NSColor labelColor]]];
            [info addArrangedSubview:[self makeLabel:(ag[@"folder"] ?: @"")
                                                font:[NSFont systemFontOfSize:11.0]
                                               color:[NSColor secondaryLabelColor]]];
            [row addArrangedSubview:info];
            [row addArrangedSubview:[self makeSpacer]];
            [row addArrangedSubview:[self makeLabel:(busy ? @"busy" : @"idle")
                                               font:[NSFont monospacedSystemFontOfSize:10.5 weight:NSFontWeightRegular]
                                              color:(busy ? [NSColor systemOrangeColor] : [NSColor secondaryLabelColor])]];
            [stack addArrangedSubview:row];
            [row.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
        }
    }

    // Error callout
    if (lastError.length > 0) {
        NSTextField *errLabel = [self makeLabel:lastError
                                           font:[NSFont systemFontOfSize:11.0]
                                          color:[NSColor systemRedColor]];
        errLabel.maximumNumberOfLines = 3;
        errLabel.lineBreakMode = NSLineBreakByWordWrapping;
        NSView *errCard = [self makeCardWithContent:errLabel];
        errCard.layer.backgroundColor = [[NSColor systemRedColor] colorWithAlphaComponent:0.10].CGColor;
        [stack addArrangedSubview:errCard];
        [errCard.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    }

    // Actions row
    BOOL transitioning = [phase isEqualToString:@"Handing over…"] || [phase isEqualToString:@"Bringing back…"];
    NSStackView *actions = [[NSStackView alloc] init];
    actions.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    actions.spacing = 8.0;

    NSButton *primaryBtn = nil;
    if ([phase isEqualToString:@"Running in cloud"]) {
        primaryBtn = [NSButton buttonWithTitle:@"Pull back now" target:self action:@selector(onPullBack:)];
    } else {
        primaryBtn = [NSButton buttonWithTitle:(transitioning ? phase : @"Hand over now")
                                        target:self
                                        action:@selector(onHandOver:)];
    }
    primaryBtn.bezelStyle = NSBezelStyleRounded;
    primaryBtn.keyEquivalent = @"\r";
    primaryBtn.enabled = !transitioning;

    NSButton *refreshBtn = [NSButton buttonWithTitle:@"↻" target:self action:@selector(onRefresh:)];
    refreshBtn.bezelStyle = NSBezelStyleRounded;
    refreshBtn.toolTip = @"Refresh status";
    [refreshBtn setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];

    [actions addArrangedSubview:primaryBtn];
    [actions addArrangedSubview:refreshBtn];
    [stack addArrangedSubview:actions];
    [actions.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    NSBox *footerDiv = [self makeDivider];
    [stack addArrangedSubview:footerDiv];
    [footerDiv.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    // Footer (or inline Quit confirmation)
    if (self.confirmingQuit) {
        NSStackView *qStack = [[NSStackView alloc] init];
        qStack.orientation = NSUserInterfaceLayoutOrientationVertical;
        qStack.alignment = NSLayoutAttributeLeading;
        qStack.spacing = 8.0;
        [qStack addArrangedSubview:[self makeLabel:@"Close Corona?"
                                              font:[NSFont systemFontOfSize:12.0 weight:NSFontWeightSemibold]
                                             color:[NSColor labelColor]]];
        NSTextField *msg = [self makeLabel:@"Lid-close handoff will stop watching until Corona is opened again."
                                      font:[NSFont systemFontOfSize:11.0]
                                     color:[NSColor secondaryLabelColor]];
        msg.maximumNumberOfLines = 2;
        msg.lineBreakMode = NSLineBreakByWordWrapping;
        [qStack addArrangedSubview:msg];
        NSStackView *qBtns = [[NSStackView alloc] init];
        qBtns.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        qBtns.spacing = 8.0;
        NSButton *cancelBtn = [NSButton buttonWithTitle:@"Cancel" target:self action:@selector(onCancelQuit:)];
        cancelBtn.controlSize = NSControlSizeSmall;
        NSButton *closeBtn = [NSButton buttonWithTitle:@"Close App" target:self action:@selector(onConfirmQuit:)];
        closeBtn.controlSize = NSControlSizeSmall;
        [qBtns addArrangedSubview:cancelBtn];
        [qBtns addArrangedSubview:closeBtn];
        [qStack addArrangedSubview:qBtns];
        NSView *qCard = [self makeCardWithContent:qStack];
        qCard.layer.backgroundColor = [[NSColor systemRedColor] colorWithAlphaComponent:0.08].CGColor;
        qCard.layer.borderColor = [[NSColor systemRedColor] colorWithAlphaComponent:0.22].CGColor;
        [stack addArrangedSubview:qCard];
        [qCard.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    } else {
        NSStackView *footer = [[NSStackView alloc] init];
        footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        NSButton *gearBtn = [NSButton buttonWithTitle:@"⚙ Settings" target:self action:@selector(onShowSettings:)];
        gearBtn.bordered = NO;
        gearBtn.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium];
        NSButton *quitBtn = [NSButton buttonWithTitle:@"⏻ Quit" target:self action:@selector(onRequestQuit:)];
        quitBtn.bordered = NO;
        quitBtn.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium];
        [footer addArrangedSubview:gearBtn];
        [footer addArrangedSubview:[self makeSpacer]];
        [footer addArrangedSubview:quitBtn];
        [stack addArrangedSubview:footer];
        [footer.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    }
}

- (NSView *)makeToggleRow:(NSString *)title subtitle:(NSString *)subtitle on:(BOOL)isOn action:(SEL)action {
    NSStackView *row = [[NSStackView alloc] init];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 10.0;

    NSStackView *left = [[NSStackView alloc] init];
    left.orientation = NSUserInterfaceLayoutOrientationVertical;
    left.alignment = NSLayoutAttributeLeading;
    left.spacing = 1.5;
    [left addArrangedSubview:[self makeLabel:title
                                        font:[NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium]
                                       color:[NSColor labelColor]]];
    [left addArrangedSubview:[self makeLabel:subtitle
                                        font:[NSFont systemFontOfSize:10.5]
                                       color:[NSColor secondaryLabelColor]]];

    NSSwitch *sw = [[NSSwitch alloc] init];
    sw.controlSize = NSControlSizeSmall;
    sw.state = isOn ? NSControlStateValueOn : NSControlStateValueOff;
    sw.target = self;
    sw.action = action;

    [row addArrangedSubview:left];
    [row addArrangedSubview:[self makeSpacer]];
    [row addArrangedSubview:sw];
    return row;
}

- (void)populateSettings:(NSStackView *)stack state:(NSDictionary *)s {
    double closeThreshold = [s[@"closeAngleThreshold"] isKindOfClass:[NSNumber class]] ? [s[@"closeAngleThreshold"] doubleValue] : 45.0;
    BOOL autoEnabled = [s[@"autoHandoffEnabled"] boolValue];
    BOOL onlyBusy = [s[@"onlyHandOffBusyAgents"] boolValue];
    BOOL launchLogin = [s[@"launchAtLoginEnabled"] boolValue];
    NSString *sleepMode = s[@"sleepMode"] ?: @"hibernate";
    NSArray *timeline = [s[@"timeline"] isKindOfClass:[NSArray class]] ? s[@"timeline"] : @[];

    NSStackView *header = [[NSStackView alloc] init];
    header.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    header.alignment = NSLayoutAttributeCenterY;
    NSButton *backBtn = [NSButton buttonWithTitle:@"‹ Back" target:self action:@selector(onShowMain:)];
    backBtn.bordered = NO;
    backBtn.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
    [header addArrangedSubview:backBtn];
    [header addArrangedSubview:[self makeSpacer]];
    [header addArrangedSubview:[self makeLabel:@"Settings"
                                          font:[NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold]
                                         color:[NSColor labelColor]]];
    [header addArrangedSubview:[self makeSpacer]];
    [stack addArrangedSubview:header];
    [header.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    NSStackView *toggles = [[NSStackView alloc] init];
    toggles.orientation = NSUserInterfaceLayoutOrientationVertical;
    toggles.alignment = NSLayoutAttributeLeading;
    toggles.spacing = 10.0;

    NSView *r1 = [self makeToggleRow:@"Auto hand-off on lid close"
                            subtitle:[NSString stringWithFormat:@"Triggers below %.0f° when undocked", closeThreshold]
                                  on:autoEnabled
                              action:@selector(onToggleAuto:)];
    [toggles addArrangedSubview:r1];
    [r1.widthAnchor constraintEqualToAnchor:toggles.widthAnchor].active = YES;
    NSBox *d1 = [self makeDivider];
    [toggles addArrangedSubview:d1];
    [d1.widthAnchor constraintEqualToAnchor:toggles.widthAnchor].active = YES;

    NSView *r2 = [self makeToggleRow:@"Only busy agents on lid close"
                            subtitle:@"Skip idle prompts so VM stays asleep"
                                  on:onlyBusy
                              action:@selector(onToggleBusy:)];
    [toggles addArrangedSubview:r2];
    [r2.widthAnchor constraintEqualToAnchor:toggles.widthAnchor].active = YES;
    NSBox *d2 = [self makeDivider];
    [toggles addArrangedSubview:d2];
    [d2.widthAnchor constraintEqualToAnchor:toggles.widthAnchor].active = YES;

    NSView *r3 = [self makeToggleRow:@"Launch at login"
                            subtitle:@"Start on boot and stay in menu bar"
                                  on:launchLogin
                              action:@selector(onToggleLaunch:)];
    [toggles addArrangedSubview:r3];
    [r3.widthAnchor constraintEqualToAnchor:toggles.widthAnchor].active = YES;

    NSView *card = [self makeCardWithContent:toggles];
    [stack addArrangedSubview:card];
    [card.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    // Config row
    NSStackView *cfgHeader = [[NSStackView alloc] init];
    cfgHeader.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    [cfgHeader addArrangedSubview:[self makeLabel:@"Configuration"
                                             font:[NSFont systemFontOfSize:11.0 weight:NSFontWeightSemibold]
                                            color:[NSColor secondaryLabelColor]]];
    [cfgHeader addArrangedSubview:[self makeSpacer]];
    [cfgHeader addArrangedSubview:[self makeLabel:[NSString stringWithFormat:@"Sleep: %@", sleepMode]
                                             font:[NSFont monospacedSystemFontOfSize:10.5 weight:NSFontWeightRegular]
                                            color:[NSColor tertiaryLabelColor]]];
    [stack addArrangedSubview:cfgHeader];
    [cfgHeader.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;

    NSStackView *cfgBtns = [[NSStackView alloc] init];
    cfgBtns.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    cfgBtns.spacing = 8.0;
    NSButton *openBtn = [NSButton buttonWithTitle:@"Open config.json" target:self action:@selector(onOpenConfig:)];
    openBtn.controlSize = NSControlSizeSmall;
    NSButton *reloadBtn = [NSButton buttonWithTitle:@"Reload" target:self action:@selector(onReloadConfig:)];
    reloadBtn.controlSize = NSControlSizeSmall;
    [cfgBtns addArrangedSubview:openBtn];
    [cfgBtns addArrangedSubview:reloadBtn];
    [stack addArrangedSubview:cfgBtns];

    // Recent Activity
    [stack addArrangedSubview:[self makeLabel:@"Recent Activity"
                                         font:[NSFont systemFontOfSize:11.0 weight:NSFontWeightSemibold]
                                        color:[NSColor secondaryLabelColor]]];
    if (timeline.count == 0) {
        [stack addArrangedSubview:[self makeLabel:@"No recent handoff activity yet."
                                             font:[NSFont systemFontOfSize:11.5]
                                            color:[NSColor tertiaryLabelColor]]];
    } else {
        NSStackView *logStack = [[NSStackView alloc] init];
        logStack.orientation = NSUserInterfaceLayoutOrientationVertical;
        logStack.alignment = NSLayoutAttributeLeading;
        logStack.spacing = 5.0;
        NSUInteger limit = MIN(timeline.count, (NSUInteger)8);
        for (NSUInteger i = 0; i < limit; i++) {
            NSDictionary *entry = timeline[i];
            NSString *line = [NSString stringWithFormat:@"%@  %@", entry[@"step"] ?: @"", entry[@"detail"] ?: @""];
            NSTextField *lf = [self makeLabel:line
                                         font:[NSFont systemFontOfSize:10.5]
                                        color:[NSColor labelColor]];
            lf.maximumNumberOfLines = 2;
            lf.lineBreakMode = NSLineBreakByWordWrapping;
            [logStack addArrangedSubview:lf];
        }
        NSView *logCard = [self makeCardWithContent:logStack];
        [stack addArrangedSubview:logCard];
        [logCard.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    }
}

- (void)onHandOver:(id)sender { (void)sender; ui_push_event(1, 0); }
- (void)onPullBack:(id)sender { (void)sender; ui_push_event(2, 0); }
- (void)onRefresh:(id)sender { (void)sender; ui_push_event(3, 0); }
- (void)onToggleAuto:(NSSwitch *)sender { ui_push_event(4, sender.state == NSControlStateValueOn ? 1 : 0); }
- (void)onToggleBusy:(NSSwitch *)sender { ui_push_event(5, sender.state == NSControlStateValueOn ? 1 : 0); }
- (void)onToggleLaunch:(NSSwitch *)sender { ui_push_event(6, sender.state == NSControlStateValueOn ? 1 : 0); }
- (void)onOpenConfig:(id)sender { (void)sender; ui_push_event(7, 0); }
- (void)onReloadConfig:(id)sender { (void)sender; ui_push_event(8, 0); }
- (void)onShowSettings:(id)sender { (void)sender; self.confirmingQuit = NO; self.showingSettings = YES; [self rebuildUI]; }
- (void)onShowMain:(id)sender { (void)sender; self.showingSettings = NO; [self rebuildUI]; }
- (void)onRequestQuit:(id)sender { (void)sender; self.confirmingQuit = YES; [self rebuildUI]; }
- (void)onCancelQuit:(id)sender { (void)sender; self.confirmingQuit = NO; [self rebuildUI]; }
- (void)onConfirmQuit:(id)sender {
    (void)sender;
    ui_push_event(9, 0);
    corona_menubar_stop_loop();
}
@end

// ── Global Status Item + Popover Host ───────────────────────────────────────

@interface CoronaMenuBarHost : NSObject
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong) CoronaPopoverController *popoverController;
- (void)setup;
- (void)applyStateJSON:(NSData *)jsonData;
@end

@implementation CoronaMenuBarHost

- (void)setup {
    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    NSStatusBarButton *btn = self.statusItem.button;
    btn.image = corona_menu_bar_crown(NO);
    btn.imagePosition = NSImageLeft;
    btn.target = self;
    btn.action = @selector(togglePopover:);

    self.popoverController = [[CoronaPopoverController alloc] init];
    self.popover = [[NSPopover alloc] init];
    self.popover.behavior = NSPopoverBehaviorTransient;
    self.popover.contentViewController = self.popoverController;
}

- (void)togglePopover:(id)sender {
    (void)sender;
    if (self.popover.isShown) {
        [self.popover performClose:nil];
    } else if (self.statusItem.button != nil) {
        [self.popover showRelativeToRect:self.statusItem.button.bounds
                                  ofView:self.statusItem.button
                           preferredEdge:NSRectEdgeMinY];
        [NSApp activateIgnoringOtherApps:YES];
    }
}

- (void)applyStateJSON:(NSData *)jsonData {
    if (jsonData == nil) return;
    id parsed = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
    if (![parsed isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *dict = (NSDictionary *)parsed;

    NSString *phase = dict[@"phase"] ?: @"Local";
    BOOL autoEnabled = [dict[@"autoHandoffEnabled"] boolValue];
    BOOL dimmed = (!autoEnabled && [phase isEqualToString:@"Local"]);

    NSStatusBarButton *btn = self.statusItem.button;
    btn.image = corona_menu_bar_crown(dimmed);

    NSString *title = @"";
    if ([phase isEqualToString:@"Running in cloud"]) {
        title = @" Cloud";
    } else if ([phase isEqualToString:@"Handing over…"]) {
        title = @" ↑";
    } else if ([phase isEqualToString:@"Bringing back…"]) {
        title = @" ↓";
    } else if ([dict[@"lidAngle"] isKindOfClass:[NSNumber class]]) {
        double angle = [dict[@"lidAngle"] doubleValue];
        if (angle < 65.0) {
            title = [NSString stringWithFormat:@" %d°", (int)angle];
        }
    }
    btn.title = title;

    [self.popoverController applyState:dict];
}

@end

static CoronaMenuBarHost *g_menubar_host = nil;

uint8_t corona_menubar_init(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        g_menubar_host = [[CoronaMenuBarHost alloc] init];
        [g_menubar_host setup];
        return 1;
    }
}

void corona_menubar_update_state(const uint8_t *json_ptr, size_t json_len) {
    if (json_ptr == NULL || json_len == 0) {
        return;
    }
    NSData *copy = [NSData dataWithBytes:json_ptr length:json_len];
    dispatch_async(dispatch_get_main_queue(), ^{
        [g_menubar_host applyStateJSON:copy];
    });
}

int32_t corona_menubar_poll_event(uint8_t *out_flag) {
    os_unfair_lock_lock(&g_ui_lock);
    if (g_ui_head == g_ui_tail) {
        os_unfair_lock_unlock(&g_ui_lock);
        if (out_flag != NULL) *out_flag = 0;
        return 0;
    }
    CoronaUiEvent ev = g_ui_queue[g_ui_head];
    g_ui_head = (g_ui_head + 1) % UI_QUEUE_CAP;
    os_unfair_lock_unlock(&g_ui_lock);
    if (out_flag != NULL) *out_flag = ev.flag;
    return ev.kind;
}

void corona_menubar_run_loop(void) {
    @autoreleasepool {
        [NSApp run];
    }
}

void corona_menubar_stop_loop(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSApp stop:nil];
        NSEvent *ev = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                         location:NSZeroPoint
                                    modifierFlags:0
                                        timestamp:0
                                     windowNumber:0
                                          context:nil
                                          subtype:0
                                            data1:0
                                            data2:0];
        [NSApp postEvent:ev atStart:YES];
    });
}
