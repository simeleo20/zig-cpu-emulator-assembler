const std = @import("std");

pub fn main() !void 
{
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();
    try assemble(allocator, "prova.asm");
}

pub fn assemble(allocator: std.mem.Allocator, fileName: []const u8) !void {
    const file = try std.fs.cwd().openFile(fileName, .{});
    defer file.close();

    const buffer = try file.readToEndAlloc(allocator, 1024 * 1024); // max 1MB
    defer allocator.free(buffer);

    var rows = std.mem.splitAny(u8, buffer, "\n\r");
    var rown: u16 = 1;

    var cleanedRows = try std.ArrayList([]const u8).initCapacity(allocator, 10);
    defer cleanedRows.deinit(allocator);
    while (rows.next()) |row| {
        // 1. Rimuovi commenti
        var it = std.mem.splitScalar(u8, row, ';');
        const clean_line = it.first();
        //processLine(clean_line) catch |err| {
        //    std.debug.print("Errore nella riga {d}: {}\n", .{rown, err});
        //};
        if (!std.mem.eql(u8,clean_line, ""))
        {
            try cleanedRows.append(allocator, clean_line);
        }
        rown+=1;
    }
    const processed = try preProcess(allocator, cleanedRows.items);
    defer allocator.free(processed.rows);
    defer allocator.free(processed.labels);
    
    const deLabelRow = processed.rows;
    const labels = processed.labels;
    _ = try process(allocator,deLabelRow,labels);
    

}
const Label = struct {
    name: []const u8,
    pos: usize
};

pub fn preProcess(allocator: std.mem.Allocator, rows:  [][]const u8)!struct { rows: [][]const u8,labels: []Label} 
{
    var labels = try std.ArrayList(Label).initCapacity(allocator, 10);
    //var outRows: [][]u8 = undefined;
    var cleanedRows = try std.ArrayList([]const u8).initCapacity(allocator, 10);
    var realCount: usize = 0;
    for (rows, 0..) |row, i|
    {
        _ = i;
        var tokens = std.mem.tokenizeAny(u8, row, " ,\t");
        //std.debug.print("{d}-{d}{s}\n", .{i,realCount,row});
        const firstToken = tokens.next() orelse continue;
        if (firstToken[firstToken.len-1] == ':')
        {
            //std.debug.print("{s}, {d}, {d}\n", .{firstToken,realCount, i});
            try labels.append(allocator, .{
                .name = firstToken[0..firstToken.len - 1],
                .pos = realCount,
            });
        }
        else {
            realCount +=1;
            try cleanedRows.append(allocator, row);
        }
    }
    return .{
        .rows = try cleanedRows.toOwnedSlice(allocator),
        .labels = try labels.toOwnedSlice(allocator)
    };
}

fn process(allocator: std.mem.Allocator, rows:  [][]const u8, labels:[]Label) ![]u16
{
    _ = allocator;
    _ = rows;
    _ = labels;


    return error.ciao;
}

fn processLine(line: []const u8) !void
{
    var words = std.mem.tokenizeAny(u8, line," \t,");
    var tokens: [4][]const u8 = undefined;
    var count: usize = 0;

    while (words.next()) |word| 
    {
        if (count < 4)
        {
            tokens[count] = word;
            count +=1;
        }
    }
    if (count == 0) return;
    _ = try encodeInstruction(tokens[0..count]);
    std.debug.print("\n", .{});
}


fn encodeInstruction(tokens: [][]const u8) !u16 {
    //const mnemonic = tokens[0];
    _ = tokens;

    return error.InvalidMnemonic;
}