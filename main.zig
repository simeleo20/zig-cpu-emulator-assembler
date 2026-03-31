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
    defer {
        for (processed.rows) |row| {allocator.free(row);}
        allocator.free(processed.rows);
        allocator.free(processed.labels);
    }

    
    const deLabelRow = processed.rows;
    const labels = processed.labels;
    const machineCode = try process(allocator,deLabelRow,labels);
    defer allocator.free(machineCode);
    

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

            const lower_row = try allocator.alloc(u8, row.len);
            
            _ = std.ascii.lowerString(lower_row, row);

            try cleanedRows.append(allocator, lower_row);
        }
    }
    return .{
        .rows = try cleanedRows.toOwnedSlice(allocator),
        .labels = try labels.toOwnedSlice(allocator)
    };
}

fn process(allocator: std.mem.Allocator, rows:  [][]const u8, labels:[]Label) ![] u16
{
    var machine = try std.ArrayList(u16).initCapacity(allocator, 10);

    for (rows) |row| 
    {
        try processLine(row, labels);
    }

    return machine.toOwnedSlice(allocator);

}

fn processLine(line: []const u8, labels:[]Label) !void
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
    const code = try encodeInstruction(tokens[0..count], labels);
    std.debug.print(" \t\t\t{x}\n", .{code});
}


const Opcode = enum(u8) {
    nope,
    add,
    addc,
    subc,
    addi,
    subi,
    jump,
    ldi,
    ld,
    st,
    screen,
    ldso,
    stso,
    And,
    Or,
    //subopcodes, 
    push=0xf0,
    pop=0xf1,
    sec=0xf2,
    ret=0xf3,
    call=0xf4,
    shl=0xf5,
    shr=0xf6,
    not=0xf7,
    cls=0xf8,
    stop=0xf9
};
const opcode = std.static_string_map.StaticStringMap(u8).initComptime(.{
    .{"nope",0},    
    .{"add",1},    
    .{"addc",2},
    .{"subc",3},
    .{"addi",4},
    .{"subi",5},
    .{"jump",6},
    .{"ldi",7},
    .{"ld",8},
    .{"st",9},
    .{"screen",0xa},
    .{"ldso",0xb},
    .{"stso",0xc},
    .{"and",0xd},
    .{"or",0xe},
    //.{"subopcodes",0xf},
    .{"push",0xf0},   
    .{"pop",0xf1},   
    .{"sec",0xf2},   
    .{"ret",0xf3},   
    .{"call",0xf4},   
    .{"shl",0xf5},   
    .{"shr",0xf6},   
    .{"not",0xf7},   
    .{"cls",0xf8},   
    .{"stop",0xf9},
});

const jmpCond = std.static_string_map.StaticStringMap(u8).initComptime(.{
    .{"always",0},    
    .{"overflow",1},    
    .{"<",2},
    .{"=",3},
    .{">",4},
    .{"!=",5},
    .{">0",6},
});
//(cond == 0)
//        ||
//        (cond == 1 && overflow==1)
//        ||
//        (cond == 2 && negative==1) // <0
//        ||
//        (cond == 3 && zero==1) // ==0
//        ||
//        (cond == 4 && negative==0 && zero==0) // >0
//        ||
//        (cond == 5 && zero==0) // !=0
//        ||
//        (cond == 6 && negative==0) // >=0
//        ||
//        (cond == 7 && carry==0) // NC
//        ||
//        (cond == 8 && carry==1) // C
//        ||
//        (cond == 9 && (negative==1 || zero==1)) // <=0
fn encodeInstruction(tokens: [][]const u8, labels:[]Label) !u16 {
    //const mnemonic = tokens[0];
    for (tokens) |tok| std.debug.print("{s} ", .{tok});
    const op = opcode.get(tokens[0]) orelse return error.invalid_opcode;
    var code: u16 = 0;
    if (op < 16)
    {
        code = @as(u16,op) << 12;
    }
    else 
    {
        code = @as(u16,op) << 8;

    }

    const opEnum = std.meta.intToEnum(Opcode,op) catch return error.invalidOpCode;



    switch (opEnum) 
    {
        .nope => return 0,
        .add,.addc,.subc,.And,.Or,.ld,.st => {
            const r1:u16 = try trnRegister(tokens[1]);
            const r2:u16 = try trnRegister(tokens[2]);
            const r3:u16 = try trnRegister(tokens[3]);
            code = (code | (r1<<8))|(r2<<4)|r3 ;
            return code;
        },
        .addi,.subi,.screen=> {
            const r1:u16 = try trnRegister(tokens[1]);
            const r2:u16 = try trnRegister(tokens[2]);
            const imm4:u16 = try trnAbsImm4(tokens[3]);
            code = (code | (r1<<8))|(r2<<4)|imm4 ;
            return code;
        },
        .jump => {

        },
        .ldi => {
            const r1:u16 = try trnRegister(tokens[1]);
            const imm:u16 = try trnImm8(tokens[ 2], labels);
            code = (code | (r1<<8))|(imm&0xff) ;
            return code;
        },
        .ldso,.stso  => {
            const r1:u16 = try trnRegister(tokens[1]);
            const imm:u16 = try trnAbsImm8(tokens[ 2]);
            code = (code | (r1<<8))|(imm&0xff) ;
            return code;
        },
        .push,.pop =>  {
            const r1:u16 = try trnRegister(tokens[1]);
            code = (code | (r1<<4)) ;
            return code;
        },
        .sec,.ret,.stop => return code,
        .call,.shl,.shr,.not  => {
            const r1:u16 = try trnRegister(tokens[1]);
            const r2:u16 = try trnRegister(tokens[2]);
            code = (code | (r1<<4) | r2) ;
            return code;
        },
        .cls => {
            const rgb:u16 = try trnAbsImm4(tokens[1]);
            code = (code | rgb) ;
            return code;
        },
    }

    return 12;
}

fn trnRegister(token:[]const u8) !u4
{
    if (token[0] == 'r')
    {
        const strN = token[1..];
        return try std.fmt.parseUnsigned(u4, strN, 10);
    }
    else 
    {
        return error.regRequired;
    }
}

fn trnAbsImm4(token:[]const u8) !u4
{


    return try std.fmt.parseUnsigned(u4, token, 0);
}

fn trnImm8(token:[]const u8, labels:[]Label) !u8
{
    const out= hilo(token, labels);
    if ( out) |val|
    {
        return @bitCast(val);
    }
    return @bitCast(try std.fmt.parseInt(i8, token, 0));
}
fn trnAbsImm8(token:[]const u8) !u8
{
    return try std.fmt.parseUnsigned(u4, token, 0);
}

fn hilo(token:[]const u8, labels:[]Label) ?u8
{

    var f:u8 = 0;
    if (token[0]=='h' and token[1] == 'i') f=1;
    if (token[0]=='l' and token[1] == 'o') f=2;

    if ((token[0]=='h' and token[1] == 'i') or (token[0]=='l' and token[1] == 'o'))
    {
        var word=std.mem.tokenizeAny(u8, token[2..], " ()");
        const lab = word.next() orelse "";

        for (labels) |label| 
        {
            if (std.mem.eql(u8,label.name, lab))
            {
                const addr:u16 = @truncate(label.pos);
                if (f==1) return @truncate(addr >> 8);
                if (f==2) return @truncate(addr);
            }
        }
    }
    return null;
}
