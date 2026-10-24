// Natywny NSPasteboard; preferowane PNG i jawne typy audio, nigdy zwykly tekst.
#import <Cocoa/Cocoa.h>
#include <string>
#include <vector>

static std::vector<uint8_t> bytesFromData(NSData* data) {
    if (!data || data.length == 0) return {};
    const auto* begin = static_cast<const uint8_t*>(data.bytes);
    return std::vector<uint8_t>(begin, begin + data.length);
}

std::vector<uint8_t> arkszeptClipboardMacOS(const std::string& kind) {
    @autoreleasepool {
        NSPasteboard* pasteboard = [NSPasteboard generalPasteboard];
        BOOL audio = kind == "audio";
        if (!audio) {
            NSData* png = [pasteboard dataForType:NSPasteboardTypePNG];
            std::vector<uint8_t> output = bytesFromData(png);
            if (!output.empty()) return output;
            NSData* tiff = [pasteboard dataForType:NSPasteboardTypeTIFF];
            if (tiff) {
                NSBitmapImageRep* bitmap = [NSBitmapImageRep imageRepWithData:tiff];
                if (bitmap) {
                    output = bytesFromData([bitmap representationUsingType:NSBitmapImageFileTypePNG
                                                               properties:@{}]);
                    if (!output.empty()) return output;
                }
            }
        } else {
            NSArray<NSString*>* types = @[
                @"public.wav", @"com.microsoft.waveform-audio", @"public.mp3",
                @"org.xiph.flac", @"public.ogg", @"org.webmproject.webm"];
            for (NSString* type in types) {
                std::vector<uint8_t> output = bytesFromData([pasteboard dataForType:type]);
                if (!output.empty()) return output;
            }
        }
        NSURL* url = [NSURL URLFromPasteboard:pasteboard];
        if (!url.isFileURL) return {};
        NSString* extension = url.pathExtension.lowercaseString;
        NSArray<NSString*>* allowed = audio ?
            @[@"wav", @"mp3", @"flac", @"ogg", @"webm"] :
            @[@"png", @"webp", @"avif", @"bmp"];
        if (![allowed containsObject:extension]) return {};
        if (!audio && [extension isEqualToString:@"bmp"]) {
            NSBitmapImageRep* bitmap = [NSBitmapImageRep imageRepWithContentsOfURL:url];
            return bytesFromData([bitmap representationUsingType:NSBitmapImageFileTypePNG
                                                       properties:@{}]);
        }
        return bytesFromData([NSData dataWithContentsOfURL:url]);
    }
}
