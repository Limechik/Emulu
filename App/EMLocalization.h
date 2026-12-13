#import <Foundation/Foundation.h>

BOOL EMUsesEnglish(void);
void EMSetUsesEnglish(BOOL english);
NSString *EMLocalized(NSString *key);
NSLocale *EMInterfaceLocale(void);
