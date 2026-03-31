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
    try saveFile("./machine.txt", machineCode);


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
    var define = std.StringHashMap([]const u8).init(allocator);
    defer define.deinit();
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
        else if (firstToken[0] == '#')
        {
            const first = tokens.next() orelse "";
            if(define.get( first) != null)
            {
                std.debug.print("esiste", .{});
            }
            else {
                try define.put( first , tokens.next() orelse "");
            }
        }
        else {
            
            var deConstStr = try std.ArrayList(u8).initCapacity(allocator, 1);
            defer deConstStr.deinit(allocator);
            tokens.reset();
            var keyPos: [5]usize = undefined;
            keyPos[0] = 0;
            var keyEnd: [5]usize = undefined;
            keyEnd[0] = 0;
            keyEnd[1] = 0;
            var count: u8 = 1;

            while (tokens.next()) |token|
            {
                const val = define.get(token);
                std.debug.print("-{s}-", .{token});
                if (val != null)
                {
                    keyPos[count] = token.ptr-row.ptr;
                    keyEnd[count] = keyPos[count]+token.len;
                    try deConstStr.appendSlice(allocator, row[keyEnd[count-1]..keyPos[count]]);
                    try deConstStr.appendSlice(allocator, val orelse "");
                    std.debug.print("token-row {any} :", .{token.ptr-row.ptr});
                    count +=1;
                }
            }
            try deConstStr.appendSlice(allocator, row[keyEnd[count-1]..row.len]);

            std.debug.print("{s}", .{deConstStr.items});

            std.debug.print("\n", .{});
            realCount +=1;

            const lower_row = try allocator.alloc(u8, deConstStr.items.len);
            _ = std.ascii.lowerString(lower_row, deConstStr.items);
            //_ = std.ascii.lowerString(deConstStr.items, deConstStr.items);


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

    for (rows, 0..) |row,i| 
    {
        const code = try processLine(row, labels, i);
        try machine.append(allocator, code);
    }

    return machine.toOwnedSlice(allocator);

}

fn processLine(line: []const u8, labels:[]Label, rowN:usize) !u16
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
    if (count == 0) return error.blankLineWhy;
    const code = try encodeInstruction(tokens[0..count], labels, rowN);
    std.debug.print(" \t\t\t{x}\n", .{code});
    return code;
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

const jmpCond = std.static_string_map.StaticStringMap(u16).initComptime(.{
    .{"a",0},    
    .{"o",1},    
    .{"<",2},
    .{"=",3},
    .{">",4},
    .{"!=",5},
    .{">=",6},
    .{"nc",7},
    .{"c",8},
    .{"<=",9},
    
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
fn encodeInstruction(tokens: [][]const u8, labels:[]Label, rowN:usize) !u16 {
    //const mnemonic = tokens[0];
    for (tokens) |tok| std.debug.print("-{s}- ", .{tok,});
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
        .nope => return code,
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
            //const r1:u16 = try trnRegister(tokens[1]);
            const cond = jmpCond.get(tokens[1]) orelse 0;
            const imm:u16 = try trnImm8(tokens[ 2],labels,rowN);
            code = ((code |  (cond<<8)) | (imm&0xff) );
            return code;
        },
        .ldi => {
            const r1:u16 = try trnRegister(tokens[1]);
            const imm:u16 = try trnImm8(tokens[ 2],labels,rowN);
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

fn trnImm8(token:[]const u8, labels:[]Label, rowN:usize) !u8
{
    const out= hilo(token, labels);
    if ( out) |val|
    {
        return @bitCast(val);
    }
    const outi= of(token, rowN, labels);


    if ( outi) |val|
    {
        const out1:u8 = @bitCast(val);
        return out1;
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

    if (f==1 or f==2)
    {
        var word=std.mem.tokenizeAny(u8, token[2..], " ()");
        const lab = word.next() orelse "";

        for (labels) |label| 
        {
            if (std.mem.eql(u8,label.name, lab))
            {
                const addr:u16 = @truncate(label.pos*2);
                if (f==1) return @truncate(addr >> 8);
                if (f==2) return @truncate(addr);
            }
        }
    }
    return null;
}
fn of(token:[]const u8, rowN:usize, labels:[]Label) ?i8
{


    if ((token[0]=='o' and token[1] == 'f'))
    {
        var word=std.mem.tokenizeAny(u8, token[2..], " ()");
        const lab = word.next() orelse "";

        for (labels) |label| 
        {
            if (std.mem.eql(u8,label.name, lab))
            {
                const labelpos: isize = @intCast(label.pos);
                const row: isize = @intCast(rowN);
                const addr:i8 = @truncate((labelpos-row-1));
                std.debug.print("addr: {d}\n", .{addr});
                return addr;
            }
        }
    }
    return null;
}
fn saveFile(path: []const u8, codes: []const u16) !void {
    const file = try std.fs.cwd().createFile(path, .{});
    defer file.close();



    // Cicliamo su ogni elemento dello slice
    for (codes) |code| {
        var formatted:[16]u8 = undefined;
        const hi:u8 = @truncate(code>>8);
        const lo:u8 = @truncate(code);
        const formatted2 = try std.fmt.bufPrint(&formatted, "0x{X:0>2},0x{X:0>2},", .{hi,lo});
        // Scrive il numero seguito da un ritorno a capo
        try file.writeAll(formatted2);
    }
}