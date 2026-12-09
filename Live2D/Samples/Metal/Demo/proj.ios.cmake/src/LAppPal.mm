/**
 * Copyright(c) Live2D Inc. All rights reserved.
 *
 * Use of this source code is governed by the Live2D Open Software license
 * that can be found at https://www.live2d.com/eula/live2d-open-software-license-agreement_en.html.
 */

#import "LAppPal.h"
#import <Foundation/Foundation.h>
#import <stdio.h>
#import <stdlib.h>
#import <stdarg.h>
#import <sys/stat.h>
#import <iostream>
#import <fstream>
#import "LAppDefine.h"

using std::endl;
using namespace Csm;
using namespace std;
using namespace LAppDefine;

double LAppPal::s_currentFrame = 0.0;
double LAppPal::s_lastFrame = 0.0;
double LAppPal::s_deltaTime = 0.0;

//csmByte* LAppPal::LoadFileAsBytes(const string filePath, csmSizeInt* outSize)
//{
//    int path_i = static_cast<int>(filePath.find_last_of("/")+1);
//    int ext_i = static_cast<int>(filePath.find_last_of("."));
//    std::string pathname = filePath.substr(0,path_i);
//    std::string extname = filePath.substr(ext_i,filePath.size()-ext_i);
//    std::string filename = filePath.substr(path_i,ext_i-path_i);
//    NSString* castFilePath = [[NSBundle mainBundle]
//                              pathForResource:[NSString stringWithUTF8String:filename.c_str()]
//                              ofType:[NSString stringWithUTF8String:extname.c_str()]
//                              inDirectory:[NSString stringWithUTF8String:pathname.c_str()]];
//
//    NSData *data = [NSData dataWithContentsOfFile:castFilePath];
//
//    if (data == nil)
//    {
//        PrintLogLn("File load failed : %s", filePath.c_str());
//        return NULL;
//    }
//    else if (data.length == 0)
//    {
//        PrintLogLn("File is loaded but file size is zero : %s", filePath.c_str());
//        return NULL;
//    }
//
//    NSUInteger len = [data length];
//    Byte *byteData = (Byte*)malloc(len);
//    memcpy(byteData, [data bytes], len);
//
//    *outSize = static_cast<Csm::csmSizeInt>(len);
//    return static_cast<Csm::csmByte*>(byteData);
//}

static bool IsAbsolutePath(const char* path)
{
    return path != NULL && path[0] == '/';
}

csmByte* LAppPal::LoadFileAsBytes(const string filePath, csmSizeInt* outSize)
{
    if (outSize == NULL)
    {
        return NULL;
    }

    *outSize = 0;

    NSString* pathString = [NSString stringWithUTF8String:filePath.c_str()];

    if (pathString == nil || pathString.length == 0)
    {
        PrintLogLn("[APP] LoadFileAsBytes failed: empty path");
        return NULL;
    }

    NSString* fullPath = nil;

    // Case 1: downloaded/local model path.
    // Example:
    // /private/var/mobile/.../Live2DModels/Alexia/Alexia.model3.json
    if (IsAbsolutePath(filePath.c_str()))
    {
        fullPath = pathString;
    }
    // Case 2: bundled model path.
    // Example:
    // Res/Resources/Haru/Haru.model3.json
    else
    {
        NSString* bundleRoot = [[NSBundle mainBundle] bundlePath];
        fullPath = [bundleRoot stringByAppendingPathComponent:pathString];
    }

    NSData* data = [NSData dataWithContentsOfFile:fullPath];

    if (data == nil)
    {
        PrintLogLn("[APP] create buffer failed: %s", [fullPath UTF8String]);
        return NULL;
    }

    if (data.length == 0)
    {
        PrintLogLn("[APP] create buffer failed, empty file: %s", [fullPath UTF8String]);
        return NULL;
    }

    NSUInteger len = [data length];

    csmByte* byteData = static_cast<csmByte*>(malloc(len));

    if (byteData == NULL)
    {
        PrintLogLn("[APP] create buffer failed, malloc failed: %s", [fullPath UTF8String]);
        return NULL;
    }

    memcpy(byteData, [data bytes], len);

    *outSize = static_cast<csmSizeInt>(len);

    PrintLogLn("[APP] create buffer: %s", filePath.c_str());

    return byteData;
}
void LAppPal::ReleaseBytes(csmByte* byteData)
{
    free(byteData);
}

void LAppPal::UpdateTime()
{
    NSDate *now = [NSDate date];
    double unixtime = [now timeIntervalSince1970];
    s_currentFrame = unixtime;
    s_deltaTime = s_currentFrame - s_lastFrame;
    s_lastFrame = s_currentFrame;
}

void LAppPal::PrintLogLn(const csmChar* format, ...)
{
    va_list args;
    Csm::csmChar buf[256];
    va_start(args, format);
    vsnprintf(buf, sizeof(buf), format, args); // 標準出力でレンダリング;
    NSLog(@"%@",[NSString stringWithCString:buf encoding:NSUTF8StringEncoding]);
    va_end(args);
}

void LAppPal::PrintMessageLn(const csmChar* message)
{
    PrintLogLn("%s", message);
}
