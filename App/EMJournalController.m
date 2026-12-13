#import "EMJournalController.h"
#import "EMLocalization.h"
#import "EMRunLog.h"

UIViewController *EMLogDetails(EMRunLogEntry *entry, NSString *fallback)
{
    if (!entry) {
        return [[[EMTextController alloc] initWithTitle:EMLocalized(@"logs.start_error") text:fallback monospaced:NO] autorelease];
    }
    NSString *output = entry.output;
    NSString *text = [NSString stringWithFormat:@"%@\n%@", entry.summary,
                      [output length] ? output : EMLocalized(@"logs.console_empty")];
    return [[[EMTextController alloc] initWithTitle:EMLocalized(@"logs.details") text:text monospaced:YES] autorelease];
}

@implementation EMJournalController {
    NSString *_directory;
    NSArray *_entries;
    NSDateFormatter *_dateFormatter;
}

- (id)initWithDirectory:(NSString *)directory
{
    self = [super init];
    if (self) {
        self.title = EMLocalized(@"logs.title");
        _directory = [directory copy];
        _dateFormatter = [[NSDateFormatter alloc] init];
        _dateFormatter.locale = EMInterfaceLocale();
        _dateFormatter.dateStyle = NSDateFormatterShortStyle;
        _dateFormatter.timeStyle = NSDateFormatterShortStyle;
    }
    return self;
}

- (void)dealloc
{
    [_directory release];
    [_entries release];
    [_dateFormatter release];
    [super dealloc];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [_entries release];
    _entries = [[EMRunLogEntry entriesInDirectory:_directory] retain];
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section
{
    return MAX(1, [_entries count]);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index
{
    EMRowCell *cell = (EMRowCell *)[table dequeueReusableCellWithIdentifier:@"Journal"];
    if (!cell) cell = [[[EMRowCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"Journal"] autorelease];
    if (![_entries count]) {
        [cell setTitle:EMLocalized(@"logs.empty") detail:nil indicator:EMRowNoIndicator];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        EMRunLogEntry *entry = [_entries objectAtIndex:index.row];
        NSString *date = [_dateFormatter stringFromDate:entry.startedAt];
        NSString *detail = [NSString stringWithFormat:@"%@  ·  %@", date, entry.midlet];
        [cell setTitle:entry.statusTitle detail:detail indicator:EMRowChevron];
        cell.selectionStyle = UITableViewCellSelectionStyleGray;
        if (entry.status == EMRunFailed || entry.status == EMRunInterrupted) cell.detailTextLabel.textColor = EMErrorText();
    }
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index
{
    if (![_entries count]) return;
    [table deselectRowAtIndexPath:index animated:YES];
    [self.navigationController pushViewController:EMLogDetails([_entries objectAtIndex:index.row], nil) animated:YES];
}
@end
