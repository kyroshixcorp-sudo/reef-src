// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// Accounts (deprecated public framework): the account store of the user's Internet accounts. Reef's session has no
// accounts database: every store is empty. ACMonitoredAccountStore (a private subclass of ACAccountStore that tells
// its delegates when accounts of some types change; methods read with the Objective-C runtime on macOS 26) has no
// account to monitor. Keynote's App Store services ask for the iTunes Store account.

#import <Foundation/Foundation.h>

NSString *const ACAccountTypeIdentifieriTunesStore = @"com.apple.account.iTunesStore";
NSString *const ACAccountStoreDidChangeNotification = @"ACAccountStoreDidChangeNotification";

@interface ACAccountType : NSObject
@property (readonly, nonatomic) NSString *identifier;
@property (readonly, nonatomic) NSString *accountTypeDescription;
@property (readonly, nonatomic) BOOL accessGranted;
@end
@implementation ACAccountType {
    NSString *_identifier;
}
- (instancetype)initWithIdentifier:(NSString *)identifier
{
    if ((self = [super init]))
        _identifier = [identifier copy];
    return self;
}
- (NSString *)identifier { return _identifier; }
- (NSString *)accountTypeDescription { return _identifier; }
- (BOOL)accessGranted { return NO; }
@end

@interface ACAccount : NSObject <NSSecureCoding>
@property (nonatomic, strong) ACAccountType *accountType;
@property (nonatomic, copy) NSString *accountDescription;
@property (nonatomic, copy) NSString *username;
@property (readonly, nonatomic) NSString *identifier;
@end
@implementation ACAccount {
    NSString *_identifier;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithAccountType:(ACAccountType *)type
{
    if ((self = [super init])) {
        _accountType = type;
        _identifier = NSUUID.UUID.UUIDString;
    }
    return self;
}
- (NSString *)identifier { return _identifier; }
- (instancetype)initWithCoder:(NSCoder *)coder { return [self initWithAccountType:nil]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
@end

@interface ACAccountStore : NSObject
@end
@implementation ACAccountStore
+ (instancetype)defaultStore
{
    static ACAccountStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [ACAccountStore new]; });
    return store;
}
- (NSArray *)accounts { return @[]; }
- (ACAccount *)accountWithIdentifier:(NSString *)identifier { return nil; }
- (ACAccountType *)accountTypeWithAccountTypeIdentifier:(NSString *)identifier { return [[ACAccountType alloc] initWithIdentifier:identifier]; }
- (NSArray *)accountsWithAccountType:(ACAccountType *)type { return @[]; }
- (void)accountsWithAccountType:(ACAccountType *)type completion:(void (^)(NSArray *, NSError *))completion
{
    if (completion)
        completion(@[], nil);
}
- (void)requestAccessToAccountsWithType:(ACAccountType *)type options:(NSDictionary *)options completion:(void (^)(BOOL, NSError *))completion
{
    if (completion)
        completion(NO, nil);
}
- (void)saveAccount:(ACAccount *)account withCompletionHandler:(void (^)(BOOL, NSError *))completion
{
    if (completion)
        completion(NO, [NSError errorWithDomain:@"com.apple.accounts" code:1 userInfo:nil]);
}
- (void)removeAccount:(ACAccount *)account withCompletionHandler:(void (^)(BOOL, NSError *))completion
{
    if (completion)
        completion(NO, [NSError errorWithDomain:@"com.apple.accounts" code:1 userInfo:nil]);
}
@end

@interface ACMonitoredAccountStore : ACAccountStore
@property (readonly) NSArray *monitoredAccounts;
@end
@implementation ACMonitoredAccountStore {
    NSHashTable *_delegates;
}
- (instancetype)initWithAccountTypes:(NSArray *)types propertiesToPrefetch:(NSArray *)properties delegate:(id)delegate
{
    if ((self = [super init])) {
        _delegates = [NSHashTable weakObjectsHashTable];
        if (delegate)
            [_delegates addObject:delegate];
    }
    return self;
}
- (instancetype)initWithAccountTypes:(NSArray *)types delegate:(id)delegate
{
    return [self initWithAccountTypes:types propertiesToPrefetch:nil delegate:delegate];
}
- (instancetype)initWithWithRemoteEndpoint:(id)endpoint effectiveBundleID:(NSString *)bundleID accountTypes:(NSArray *)types
                     propertiesToPrefetch:(NSArray *)properties delegate:(id)delegate
{
    return [self initWithAccountTypes:types propertiesToPrefetch:properties delegate:delegate];
}
- (NSArray *)monitoredAccounts { return @[]; }
- (ACAccount *)monitoredAccountWithIdentifier:(NSString *)identifier { return nil; }
- (void)addDelegate:(id)delegate { if (delegate) [_delegates addObject:delegate]; }
- (void)removeDelegate:(id)delegate { [_delegates removeObject:delegate]; }
- (void)registerSynchronouslyWithError:(NSError **)error
{
    if (error)
        *error = nil;
}
// The monitor is registered at once: there is nothing to load.
- (void)registerWithCompletion:(void (^)(id, id))completion
{
    if (completion)
        completion(nil, nil);
}
@end
