//
//  SPSocialDatabase.m
//  Spotify
//

#import "SPSocialDatabase.h"
#import <sqlite3.h>

@interface SPSocialDatabase ()
@property (nonatomic, strong) dispatch_queue_t dbQueue;
@property (nonatomic, assign) sqlite3 *db;
@property (nonatomic, copy, nullable) NSString *activeUserId;
@end

@implementation SPSocialDatabase

+ (instancetype)shared {
    static SPSocialDatabase *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [SPSocialDatabase new]; });
    return instance;
}

- (instancetype)init {
    if (self = [super init]) {
        _dbQueue = dispatch_queue_create("com.dyyxs.spotify.social.sqlite", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)dealloc {
    if (_db) {
        sqlite3_close(_db);
        _db = NULL;
    }
}

- (void)switchToUserId:(nullable NSString *)userId {
    dispatch_sync(self.dbQueue, ^{
        if ([self.activeUserId isEqualToString:userId] && (userId == nil || self.db != NULL)) {
            return;
        }
        if (self.db) {
            sqlite3_close(self.db);
            self.db = NULL;
        }
        self.activeUserId = [userId copy];
        if (userId.length == 0) return;

        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *safeId = [[userId componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@"_"];
        NSString *path = [docs stringByAppendingPathComponent:[NSString stringWithFormat:@"spotify_social_%@.sqlite3", safeId]];
        if (sqlite3_open(path.UTF8String, &self->_db) != SQLITE_OK) {
            if (self.db) { sqlite3_close(self.db); self.db = NULL; }
            return;
        }
        [self execLocked:@"PRAGMA journal_mode=WAL;"];
        [self execLocked:@"CREATE TABLE IF NOT EXISTS kv_store (key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at REAL NOT NULL);"];
        [self execLocked:@"CREATE TABLE IF NOT EXISTS relation_users (relation TEXT NOT NULL, sort_order INTEGER NOT NULL, user_id TEXT NOT NULL, json TEXT NOT NULL, PRIMARY KEY (relation, user_id));"];
        [self execLocked:@"CREATE TABLE IF NOT EXISTS conversations (id TEXT PRIMARY KEY, sort_order INTEGER NOT NULL, json TEXT NOT NULL);"];
        [self execLocked:@"CREATE TABLE IF NOT EXISTS messages (id INTEGER PRIMARY KEY, conversation_id TEXT NOT NULL, client_msg_id TEXT NOT NULL, json TEXT NOT NULL);"];
        [self execLocked:@"CREATE INDEX IF NOT EXISTS idx_messages_conv ON messages (conversation_id, id DESC);"];
    });
}

- (void)execLocked:(NSString *)sql {
    if (!self.db) return;
    sqlite3_exec(self.db, sql.UTF8String, NULL, NULL, NULL);
}

- (nullable NSString *)jsonStringFromObject:(id)obj {
    if (!obj) return nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

- (nullable id)objectFromJSONString:(nullable NSString *)str {
    if (str.length == 0) return nil;
    NSData *data = [str dataUsingEncoding:NSUTF8StringEncoding];
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

#pragma mark - Self Profile

- (void)saveSelfProfile:(SPSocialUser *)user {
    if (!user) return;
    NSString *json = [self jsonStringFromObject:[user toDictionary]];
    if (!json) return;
    dispatch_async(self.dbQueue, ^{
        if (!self.db) return;
        const char *sql = "INSERT OR REPLACE INTO kv_store (key, value, updated_at) VALUES ('self_profile', ?, ?);";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self.db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_text(stmt, 1, json.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_double(stmt, 2, CFAbsoluteTimeGetCurrent());
            sqlite3_step(stmt);
        }
        sqlite3_finalize(stmt);
    });
}

- (nullable SPSocialUser *)loadSelfProfile {
    __block SPSocialUser *result = nil;
    dispatch_sync(self.dbQueue, ^{
        if (!self.db) return;
        const char *sql = "SELECT value FROM kv_store WHERE key = 'self_profile' LIMIT 1;";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self.db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            if (sqlite3_step(stmt) == SQLITE_ROW) {
                const unsigned char *text = sqlite3_column_text(stmt, 0);
                if (text) {
                    NSDictionary *dict = [self objectFromJSONString:[NSString stringWithUTF8String:(const char *)text]];
                    result = [SPSocialUser fromDictionary:dict];
                }
            }
        }
        sqlite3_finalize(stmt);
    });
    return result;
}

#pragma mark - Relations

- (void)saveUsers:(NSArray<SPSocialUser *> *)users forRelation:(NSString *)relationType {
    if (relationType.length == 0) return;
    NSArray<SPSocialUser *> *copy = [users copy] ?: @[];
    dispatch_async(self.dbQueue, ^{
        if (!self.db) return;
        [self execLocked:@"BEGIN IMMEDIATE;"];
        sqlite3_stmt *del = NULL;
        if (sqlite3_prepare_v2(self.db, "DELETE FROM relation_users WHERE relation = ?;", -1, &del, NULL) == SQLITE_OK) {
            sqlite3_bind_text(del, 1, relationType.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_step(del);
        }
        sqlite3_finalize(del);

        sqlite3_stmt *ins = NULL;
        const char *sql = "INSERT OR REPLACE INTO relation_users (relation, sort_order, user_id, json) VALUES (?, ?, ?, ?);";
        if (sqlite3_prepare_v2(self.db, sql, -1, &ins, NULL) == SQLITE_OK) {
            for (NSInteger i = 0; i < (NSInteger)copy.count; i++) {
                SPSocialUser *u = copy[i];
                NSString *json = [self jsonStringFromObject:[u toDictionary]];
                if (!json) continue;
                sqlite3_reset(ins);
                sqlite3_bind_text(ins, 1, relationType.UTF8String, -1, SQLITE_TRANSIENT);
                sqlite3_bind_int(ins, 2, (int)i);
                sqlite3_bind_text(ins, 3, u.userId.UTF8String, -1, SQLITE_TRANSIENT);
                sqlite3_bind_text(ins, 4, json.UTF8String, -1, SQLITE_TRANSIENT);
                sqlite3_step(ins);
            }
        }
        sqlite3_finalize(ins);
        [self execLocked:@"COMMIT;"];
    });
}

- (NSArray<SPSocialUser *> *)loadUsersForRelation:(NSString *)relationType {
    __block NSMutableArray<SPSocialUser *> *out = [NSMutableArray array];
    if (relationType.length == 0) return out;
    dispatch_sync(self.dbQueue, ^{
        if (!self.db) return;
        const char *sql = "SELECT json FROM relation_users WHERE relation = ? ORDER BY sort_order ASC;";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self.db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_text(stmt, 1, relationType.UTF8String, -1, SQLITE_TRANSIENT);
            while (sqlite3_step(stmt) == SQLITE_ROW) {
                const unsigned char *text = sqlite3_column_text(stmt, 0);
                if (text) {
                    NSDictionary *d = [self objectFromJSONString:[NSString stringWithUTF8String:(const char *)text]];
                    SPSocialUser *u = [SPSocialUser fromDictionary:d];
                    if (u) [out addObject:u];
                }
            }
        }
        sqlite3_finalize(stmt);
    });
    return out;
}

#pragma mark - Conversations & Messages

- (void)saveConversations:(NSArray<SPSocialConversation *> *)conversations {
    NSArray<SPSocialConversation *> *copy = [conversations copy] ?: @[];
    dispatch_async(self.dbQueue, ^{
        if (!self.db) return;
        [self execLocked:@"BEGIN IMMEDIATE;"];
        [self execLocked:@"DELETE FROM conversations;"];
        sqlite3_stmt *ins = NULL;
        const char *sql = "INSERT OR REPLACE INTO conversations (id, sort_order, json) VALUES (?, ?, ?);";
        if (sqlite3_prepare_v2(self.db, sql, -1, &ins, NULL) == SQLITE_OK) {
            for (NSInteger i = 0; i < (NSInteger)copy.count; i++) {
                SPSocialConversation *c = copy[i];
                NSString *json = [self jsonStringFromObject:[c toDictionary]];
                if (!json) continue;
                sqlite3_reset(ins);
                sqlite3_bind_text(ins, 1, c.conversationId.UTF8String, -1, SQLITE_TRANSIENT);
                sqlite3_bind_int(ins, 2, (int)i);
                sqlite3_bind_text(ins, 3, json.UTF8String, -1, SQLITE_TRANSIENT);
                sqlite3_step(ins);
            }
        }
        sqlite3_finalize(ins);
        [self execLocked:@"COMMIT;"];
    });
}

- (NSArray<SPSocialConversation *> *)loadConversations {
    __block NSMutableArray<SPSocialConversation *> *out = [NSMutableArray array];
    dispatch_sync(self.dbQueue, ^{
        if (!self.db) return;
        const char *sql = "SELECT json FROM conversations ORDER BY sort_order ASC;";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self.db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            while (sqlite3_step(stmt) == SQLITE_ROW) {
                const unsigned char *text = sqlite3_column_text(stmt, 0);
                if (text) {
                    NSDictionary *d = [self objectFromJSONString:[NSString stringWithUTF8String:(const char *)text]];
                    SPSocialConversation *c = [SPSocialConversation fromDictionary:d];
                    if (c) [out addObject:c];
                }
            }
        }
        sqlite3_finalize(stmt);
    });
    return out;
}

- (void)saveMessages:(NSArray<SPSocialMessage *> *)messages forConversationId:(NSString *)conversationId {
    if (messages.count == 0 || conversationId.length == 0) return;
    NSArray<SPSocialMessage *> *copy = [messages copy];
    dispatch_async(self.dbQueue, ^{
        if (!self.db) return;
        [self execLocked:@"BEGIN IMMEDIATE;"];
        sqlite3_stmt *ins = NULL;
        const char *sql = "INSERT OR REPLACE INTO messages (id, conversation_id, client_msg_id, json) VALUES (?, ?, ?, ?);";
        if (sqlite3_prepare_v2(self.db, sql, -1, &ins, NULL) == SQLITE_OK) {
            for (SPSocialMessage *m in copy) {
                NSString *json = [self jsonStringFromObject:[m toDictionary]];
                if (!json) continue;
                sqlite3_reset(ins);
                sqlite3_bind_int64(ins, 1, [m.messageId longLongValue]);
                sqlite3_bind_text(ins, 2, conversationId.UTF8String, -1, SQLITE_TRANSIENT);
                sqlite3_bind_text(ins, 3, (m.clientMsgId ?: @"").UTF8String, -1, SQLITE_TRANSIENT);
                sqlite3_bind_text(ins, 4, json.UTF8String, -1, SQLITE_TRANSIENT);
                sqlite3_step(ins);
            }
        }
        sqlite3_finalize(ins);
        [self execLocked:@"COMMIT;"];
    });
}

- (void)markMessageRecalledWithId:(NSString *)messageId inConversationId:(NSString *)conversationId {
    if (messageId.length == 0 || conversationId.length == 0) return;
    int64_t mid = [messageId longLongValue];
    NSString *cid = [conversationId copy];
    dispatch_async(self.dbQueue, ^{
        if (!self.db) return;
        const char *selSql = "SELECT json FROM messages WHERE id = ? AND conversation_id = ? LIMIT 1;";
        sqlite3_stmt *sel = NULL;
        NSString *existingJSON = nil;
        if (sqlite3_prepare_v2(self.db, selSql, -1, &sel, NULL) == SQLITE_OK) {
            sqlite3_bind_int64(sel, 1, mid);
            sqlite3_bind_text(sel, 2, cid.UTF8String, -1, SQLITE_TRANSIENT);
            if (sqlite3_step(sel) == SQLITE_ROW) {
                const unsigned char *text = sqlite3_column_text(sel, 0);
                if (text) existingJSON = [NSString stringWithUTF8String:(const char *)text];
            }
        }
        sqlite3_finalize(sel);
        if (!existingJSON) return;

        NSDictionary *orig = [self objectFromJSONString:existingJSON];
        if (![orig isKindOfClass:NSDictionary.class]) return;
        NSMutableDictionary *mut = [orig mutableCopy];
        mut[@"type"] = @"recalled";
        mut[@"body"] = NSLocalizedString(@"撤回了一条消息", nil);
        mut[@"recalled"] = @YES;
        [mut removeObjectForKey:@"payload"];
        NSString *updatedJSON = [self jsonStringFromObject:mut];
        if (!updatedJSON) return;

        const char *updSql = "UPDATE messages SET json = ? WHERE id = ? AND conversation_id = ?;";
        sqlite3_stmt *upd = NULL;
        if (sqlite3_prepare_v2(self.db, updSql, -1, &upd, NULL) == SQLITE_OK) {
            sqlite3_bind_text(upd, 1, updatedJSON.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_int64(upd, 2, mid);
            sqlite3_bind_text(upd, 3, cid.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_step(upd);
        }
        sqlite3_finalize(upd);
    });
}

- (NSArray<SPSocialMessage *> *)loadMessagesForConversationId:(NSString *)conversationId limit:(NSInteger)limit {
    __block NSMutableArray<SPSocialMessage *> *rev = [NSMutableArray array];
    if (conversationId.length == 0) return rev;
    dispatch_sync(self.dbQueue, ^{
        if (!self.db) return;
        const char *sql = "SELECT json FROM messages WHERE conversation_id = ? ORDER BY id DESC LIMIT ?;";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self.db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_text(stmt, 1, conversationId.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_int(stmt, 2, (int)MAX(1, limit));
            while (sqlite3_step(stmt) == SQLITE_ROW) {
                const unsigned char *text = sqlite3_column_text(stmt, 0);
                if (text) {
                    NSDictionary *d = [self objectFromJSONString:[NSString stringWithUTF8String:(const char *)text]];
                    SPSocialMessage *m = [SPSocialMessage fromDictionary:d];
                    if (m) [rev addObject:m];
                }
            }
        }
        sqlite3_finalize(stmt);
    });
    return [[rev reverseObjectEnumerator] allObjects];
}

- (nullable NSString *)latestMessageIdForConversationId:(NSString *)conversationId {
    __block NSString *latest = nil;
    if (conversationId.length == 0) return nil;
    dispatch_sync(self.dbQueue, ^{
        if (!self.db) return;
        const char *sql = "SELECT MAX(id) FROM messages WHERE conversation_id = ?;";
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self.db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_text(stmt, 1, conversationId.UTF8String, -1, SQLITE_TRANSIENT);
            if (sqlite3_step(stmt) == SQLITE_ROW && sqlite3_column_type(stmt, 0) != SQLITE_NULL) {
                latest = [NSString stringWithFormat:@"%lld", sqlite3_column_int64(stmt, 0)];
            }
        }
        sqlite3_finalize(stmt);
    });
    return latest;
}

@end
