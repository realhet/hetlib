module het.parser;  import het, std.variant; 
version(/+$DIDE_REGION Tokenizer+/all)
{
	
	//Todo: size_t-re atallni
	//TEST: testTokenizer()
	
	const CompilerVersion = 100; 
	
	//Todo: __EOF__ means end of file , must work inside a comment as well
	
	//Todo: DIDE jegyezze meg a file kurzor/ablak-poziciokat is
	//Todo: kulon kezelni az in-t, mint operator es mint type modifier
	//Todo: ha elbaszott string van, a parsolas addigi eredmenye ne vesszen el, hogy a syntaxHighlighter tudjon vele mit kezdeni
	//Todo: syntax highlight: a specialis karakter \ dolgoknak a stringekben lehetne masmilyen szine.
	//Todo: syntax highlight: a tokenstring egesz hatter alapszine legyen masmilyen. Ezt valahogy bele kell vinni az uj editorba.
	//Todo: editor: save form position FFS
	//Todo: syntax: x"ab01" hex stringeket kezelni. Bugos
	
	//refactor to anonym -> ebben elvileg a delphi jobb.
	
	//Todo: camelCase
	
	//Todo: highlight escaped strings
	//Todo: highlight regex strings
	//Todo: nem kell a token.data-t azonnal kiszamolni. Csak lazy modon.
	//Todo: TokenKind. camelCase
	
	//Todo: "/+ newline //+ is bad.
	
	//Todo: detect 3 spaces exotic indent.
	
	enum TokenKind
	{ unknown, comment, identifier, keyword, special, operator, literalString, literalChar, literalInt, literalFloat}; 
	
	@trusted string tokenize(string fileName, string sourceText, out Token[] tokens, WhitespaceStats* whitespaceStats=null) //returns error of any
	{ auto t = scoped!Tokenizer;  return t.tokenize(fileName, sourceText, tokens, whitespaceStats); } 
	
	deprecated("use SourceCode class") Token[] syntaxHighLight(string fileName, string src, ubyte* res, ushort* hierarchy, char* bigComments, int bigCommentsLen)
	{
		Token[] tokens; 
		tokenize("", src, tokens);    //Todo: nem jo, nincs error visszaadas
		syntaxHighLight(fileName, tokens, src.length, res, hierarchy, bigComments, bigCommentsLen); 
		
		return tokens; 
	} 
	
	auto decodeBigComments(char[] raw)
	{
		string[int] res; 
		foreach(s; raw.toStr.split("\n"))
		{
			string p0, p1; 
			s.split2(":", p0, p1); 
			res[p0.to!int] = p1; 
		}
		return res; 
	} 
	
	struct SourceLine
	{
		 //SourceLine ///////////////////////////////
		string sourceText; 
		ubyte[] syntax; 
		ushort[] hierarchy; 
	} 
	
	class SourceCode
	{
		 //SourceCode ///////////////////////////////
		File file; 
		string sourceText; 
		
		bool showError; 
		
		//results after process:
		Token[] tokens; 
		string error; 
		ubyte[] syntax; 
		ushort[] hierarchy; 
		string[int] bigComments; 
		WhitespaceStats whitespaceStats; 
		
		void	checkConsistency()
		{
			//enforce(text.length == lines.map!"a.length".sum + (max(lines.length.to!int-1, 0)), "text <> lines");
			//enforce(text.length == syntax.length, "text <> syntax");
			//enforce(text.length == hierarchy.length, "text <> hierarchy");
		} 
		
		private void clearResult()
		{
			tokens = []; 
			error = ``; 
			syntax.clear; 
			hierarchy.clear; 
			bigComments.clear; 
			whitespaceStats = WhitespaceStats.init; 
		} 
		
		void foreachLine(T)(T delegate(int idx, string line, ubyte[] syntax) callBack)
		if(is(T==void) || is(T==bool))
		{
			auto syn = syntax; 
			int idx; 
			foreach(line; sourceText.splitter('\n'))
			{
				auto synLine = syn.fetchFrontN(line.length+1/+newLine+/); 
				if(synLine.length > line.length)
				synLine.popBack; 
				
				if(line.endsWith('\r'))
				{ line.popBack; synLine.popBack; }
				
				static if(is(T==void))
				{ callBack(idx++, line, synLine); }else
				{
					if(!callBack(idx++, line, synLine))
					break; 
				}
			}
		} 
		
		int lineCount()
		{
			if(tokens.empty)
			return sourceText.count('\n').to!int+1; 
			return tokens[$-1].line + sourceText[tokens[$-1].pos..$].count('\n').to!int + 1; 
		} 
		
		auto seekLine(int lineDst)
		{
			int pos, line; 
			if(lineDst<=0)
			return pos; 
			if(!tokens.empty)
			{
				auto tokenIdx = tokens.map!"a.line".assumeSorted.lowerBound(lineDst-1).length.to!int-1; 
				if(tokenIdx>0)
				{
					pos	= tokens[tokenIdx].pos; 
					line	= tokens[tokenIdx].line; 
				}
			}
			
			if(line==lineDst)
			while(pos>0 && sourceText[pos-1]!='\n')
			pos--; 
			
			while(line<lineDst)
			{
				auto i = sourceText[pos..$].indexOf('\n'); 
				if(i<0)
				return sourceText.length.to!int; 
				
				pos += i+1; 
				line++; 
			}
			
			return pos; 
		} 
		
		int[2] getLineRange(int i)
		{
			if(i<0 || i>=lineCount)
			return (int[2]).init; 
			int pos = seekLine(i); 
			auto j = sourceText[pos..$].indexOf('\n'); 
			int pos2; 
			if(j<0)
			pos2 = sourceText.length.to!int; 
			else pos2 = pos + j.to!int; 
			return [pos, pos2]; 
		} 
		
		auto getLine(int i)
		{
			SourceLine res; 
			
			auto r = getLineRange(i); 
			if(r[0] < r[1])
			{
				res.sourceText	= sourceText[r[0]..r[1]]; 
				res.syntax	= syntax	[r[0]..r[1]]; 
				res.hierarchy	= hierarchy	[r[0]..r[1]]; 
			}
			
			return res; 
		} 
		
		auto getLineText	  (int i)	
		{ return getLine(i).sourceText	; } 
		auto getLineSyntax		(int i)
		{ return getLine(i).syntax	; } 
		auto getLineHierarchy(int i)
		{ return getLine(i).hierarchy	; } 
		
		this(string sourceText)
		{ this(sourceText, File("")); } 
		this(File file)
		{ this(file.readText(true), file); } 
		this(string sourceText, File file)
		{
			//lineOfs = chain([-1], lines.map!"cast(int)a.length".cumulativeFold!"a+b+1").array;
			
			this.sourceText = sourceText; 
			this.file = file; 
			
			process; 
		} 
		
		void process()
		{
			clearResult; 
			
			hierarchy.length = syntax.length = sourceText.length; 
			
			error = tokenize(file.fullName, sourceText, tokens, &whitespaceStats); 
			
			if(error == "")
			{
				auto bigc = new char[0x10000]; 
				error = syntaxHighLight(file.fullName, tokens, sourceText.length, syntax.ptr, hierarchy.ptr, bigc.ptr, bigc.length.to!int); 
				bigComments = decodeBigComments(bigc); 
			}
			
			if(showError)
			if(error != "")
			WARN(error); 
			
			checkConsistency; 
		} 
	} 
	
	
	struct Token
	{
		 //Token //////////////////////////////
		Variant data; 
		int id; //emuns: operator, keyword
		int pos, length; //Todo: length OR source is redundant
		int line, posInLine; 
		int preWhite, postWhite; //before and after this token
		int level; //hiehrarchy level in [] () {} q{}
		string source; 
		
		TokenKind kind; 
		bool isTokenString; //it is inside the outermost tokenstring. Calculated in Parser.tokenize.BracketHierarchy, not in tokenizer.
												//update: 210520: implemented in syntaxHighlighter too.
		
		bool isBuildMacro; ////@ comments right after a newline or at the beginning of the file. Calculated in parser.collectBuildMacros
		
		/*
			string toString() const{
					return "%-20s: %s %s".format(kind, level, source);//~" "~(!data ? "" : data.text);
				}
		*/
		
		static void dumpStruct()
		{
			 //Todo: make it accessible from utils
			foreach(name; FieldNameTuple!Token)
			{ print(format!"%-16s %4d %4d"(name, mixin(name, ".offsetof"), mixin(name, ".sizeof"))); }
		} 
		
		
		@property int endPos() const
		{ return pos+length; } 
		
		void toString(scope void delegate(const(char)[]) sink, FormatSpec!char fmt)
		{
					 if(fmt.spec == 'u')
			put(sink, format!"%-20s: %s %s"(kind, level, source)); 
			else if(fmt.spec == 't') put(sink, format!"%s\t%s\t%s"(kind, level, source)); 
			else put(sink, source ~ "("~level.text~")"); 
		} 
		
		bool isOperator(int op)           const
		{ return id==op && kind==TokenKind.operator; } 
		int isOperator(int op1, int op2) const
		{ return kind==TokenKind.operator ? cast(int)id.among(op1, op2) : 0; } 
		bool isKeyword ()		const	
		{ return kind==TokenKind.keyword; } 
		bool isKeyword (int	kw)		const
		{ return id==kw &&	kind==TokenKind.keyword; } 
		bool isIdentifier()	  const
		{ return kind==TokenKind.identifier; } 
		bool isIdentifier(string s)		const
		{ return isIdentifier && source==s; } 
		bool isIdentifier(string s, int level)   const
		{ return isIdentifier && this.level==level && source==s; } 
		bool isComment()	    const
		{ return kind==TokenKind.comment; } 
		bool isSlashSlasComment()	    const
		{ return isComment && source.startsWith("//"); } 
		bool isDoxigenComment()	    const
		{ return isComment && ["///", "/**", "/++"].map!(a => source.startsWith(a)).any; } 
		
		bool isString()	              const
		{ return kind==TokenKind.literalString; } 
		bool isChar()	              const
		{ return kind==TokenKind.literalChar; } 
		bool isInt()	              const
		{ return kind==TokenKind.literalInt; } 
		bool isFloat()	              const
		{ return kind==TokenKind.literalFloat; } 
		bool isNumeric()               const
		{ return isInt || isFloat; } 
		bool isLiteral()              const
		{ return isString || isChar || isInt || isFloat; } 
		
		bool isKeyword (in int[] kw)	 const
		{ return kind==TokenKind.keyword	&& kw.map!(k => id==k).any; } 
		bool isOperator(in int[] op)	 const
		{ return kind==TokenKind.operator	&& op.map!(o => id==o).any; } 
		
		bool isAttribute() const
		{
			immutable allAttributes = [
				kwextern, kwpublic, kwprivate, kwprotected, kwexport, kwpackage,
				kwstatic,
				kwoverride, kwfinal, kwabstract,
				kwalign, kwdeprecated, kwpragma,
				kwsynchronized,
				kwimmutable, kwconst, kwshared, kwinout, kw__gshared,
				kwauto, kwscope,
				kwref, kwreturn, /*return must handled manually inside statement blocks*/
				kwnothrow,
				kwpure,
			]; 
			return isKeyword(allAttributes); 
		} 
		
		bool isHierarchyOpen() const
		{
			 //Todo: slow
			return kind==TokenKind.operator && ["{","[","(","q{"].canFind(source); 
		} 
		
		bool isHierarchyClose() const
		{
			 //Todo: slow
			return kind==TokenKind.operator && ["}","]",")"].canFind(source); 
		} 
		
		//return the level. If the token is { ( [ q{, it decreases the result by 1. Doesn't care about: } ] )
		int baseLevel() const
		{ return level - (isHierarchyOpen ? 1 : 0); } 
		
		string comment() const
		{
			assert(kind == TokenKind.comment); 
			string s = source; 
			if(s.startsWith("//"))
			s = s[2..$]; 
			else if(s.startsWith("/*") ||  s.startsWith("/+")) s = s[2..$-2]; 
			else assert(0, "invalid comment source format"); 
			return s; 
		} 
		
		//shorthand
		//bool opEquals(string s) const { return source==s; } //todo: this conflicted with the linker when importing het.parser.
		
		void raiseError(string msg, string fileName="")
		{ throw new Exception(format(`%s(%d:%d): Error at "%s": %s`, fileName, line+1, posInLine+1, source, msg)); } 
		
		//intelligent checkers
		
		bool among_one(string op)() const
		{
					 static if(op=="(")
			return isOperator(oproundBracketOpen); 
			else static if(op==")") return isOperator(oproundBracketClose); 
			else static if(op=="[") return isOperator(opsquareBracketOpen); 
			else static if(op=="]") return isOperator(opsquareBracketClose); 
			else static if(op=="{") return isOperator(opcurlyBracketOpen); 
			else static if(op=="}") return isOperator(opcurlyBracketClose); 
			else static if(op==",") return isOperator(opcomma); 
			else static if(op==":") return isOperator(opcolon); 
			else static if(op==";") return isOperator(opsemiColon); 
			else static if(op=="!") return isOperator(opnot); 
			else static if(op=="@") return isOperator(opatSign); 
			else static if(op=="=") return isOperator(opassign); 
			else static if(op=="is") return isOperator(opis); 
			else static if(op=="alias") return isKeyword(kwalias); 
			else static if(op=="enum") return isKeyword(kwenum); 
			else static if(op=="struct") return isKeyword(kwstruct); 
			else static if(op=="union") return isKeyword(kwunion); 
			else static if(op=="class") return isKeyword(kwclass); 
			else static if(op=="interface") return isKeyword(kwinterface); 
			else static if(op=="template") return isKeyword(kwtemplate); 
			else static if(op=="module") return isKeyword(kwmodule); 
			else static if(op=="mixin") return isKeyword(kwmixin); 
			else static if(op=="import") return isKeyword(kwimport); 
			else static if(op=="unittest") return isKeyword(kwunittest); 
			else static assert(0, "Unknown operator string: "~op); 
		} 
		
		int among_idx(string ops)() const
		{
			static foreach(idx, op; ops.split(" "))
			if(among_one!op)
			return int(idx); 
			return -1; 
		} 
		
		bool among(string ops)() const
		{
			static if(ops.split(" ").length>1)
			return among_idx!ops >= 0; 
			else return among_one!ops; 
		} 
		
		bool among(string ops)(int level) const
		{ return this.level==level && among!ops; } 
		
	} 
	
	int baseLevel(in Token[] tokens)
	{ return tokens.length ? tokens[0].baseLevel : 0; } 
	
	//TokenRange //////////////////////////////////////////////////////////////////////////////
	
	struct TokenRange
	{
		Token[] allTokens; //the full range
		int st, en; //start, end(excluding), index
		
		void clamp()
		{
			st.maximize(0); 
			en.minimize(allTokens.length.to!int); 
		} 
		
		/// Access the original range. It is faster, but can't see out of itself.
		Token[] tokens()
		{
			clamp; 
			return allTokens[st..en]; 
		} 
		
		this(Token[] tokens)
		{
			allTokens = tokens; 
			st=0; 
			en = tokens.length.to!int; 
			clamp; 
		} 
		
		this(Token[] tokens, int start, int end)
		{
			allTokens = tokens; 
			st = start; 
			en = end; 
			clamp; 
		} 
		
		ref Token opIndex(int idx)
		{
			int i = st+idx; 
			if(!(i.inRange(allTokens)))
			ERR("out of bounds"); 
			return allTokens[i]; 
		} 
		
		int opDollar(size_t dim : 0)() const
		{ return length; } 
		
		int[2] opSlice(size_t dim : 0)(int start, int end)
		{ return [start, end]; } 
		
		auto opSlice()
		{ return this; } 
		
		auto opIndex(int[2] r)
		{
			r[] += st; 
			r[0].maximize(0); 
			r[1].minimize(allTokens.length.to!int); //automatic clamp
			return TokenRange(allTokens, r[0], r[1]); 
		} 
		
		@property int	length() const
		{ return max(en-st, 0); } 
		@property void	length(int newLength)
		{ en = min(st + max(newLength, 0), allTokens.length.to!int); } //it clamps automatically
		
		bool empty() const
		{ return st>=en; } 
		ref Token front()
		{ return allTokens[st  ]; } 	 void popFront()
		{ st++; } 
		ref Token back ()
		{ return allTokens[en-1]; } 	 void popBack ()
		{ en--; } 
		//ref Token front_safe(){ enforce( st   .inRange(allTokens), "TokenRange.front out of bounds"); return front; }
		//ref Token back_safe (){ enforce((en-1).inRange(allTokens), "TokenRange.back out of bounds" ); return back ; }
		auto save()
		{ return this; } 
		
		bool extendFront()
		{
			int i = prevNonComment(allTokens, st); 
			if(i.inRange(allTokens))
			{ st = i; return true; }
			return false; 
		} 
		
		bool extendBack()
		{
			int i = nextNonComment(allTokens, en-1); 
			if(i.inRange(allTokens))
			{ en = i+1; return true; }
			return false; 
		} 
	} 
	
	/// Seeks the front of the range until the condition is reached
	/// If fails, it preserves the original range
	
	bool seekStart(alias fun)(ref TokenRange range)
	{
		auto idx = range.tokens.countUntil!fun; //Note: For optimal speed, the Token[] must be exposed whenever it is possible.
		if(idx>=0)
		{ range.st += idx; 	return true; }
		else { return false; }
	} 
	
	/// Seek from the start of the range and set the end of the range to include the token satisfying the condition.
	/// If fails, it preserves the original range
	bool seekEnd(alias fun)(ref TokenRange range)
	{
		auto idx = range.tokens.countUntil!fun; 
		if(idx>=0)
		{ range.en = range.st + idx.to!int + 1; 	return true; }
		else { return false; }
	} 
	
	int nextNonComment(in Token[] tokens, int i)
	{
		if((i+1).inRange(tokens))
		do
		{ i++; }while(i<tokens.length && tokens[i].isComment); 
		return i; 
	} 
	
	int prevNonComment(in Token[] tokens, int i)
	{
		if((i-1).inRange(tokens))
		do
		{ i--; }while(i>=0 && tokens[i].isComment); 
		return i; 
	} 
	
	
	//helper functs ///////////////////////////////////////////////////////////////////////////
	
	string transformLeadingSpacesToTabs(string original, int spacesPerTab=2)
	in(original != "", "This is here to test a multiline header with a contract.")
	//out{ assert(1, "ouch"); }
	{
		
		string process(string s)
		{
			s = stripRight(s); 
			int cnt; 
			string spaces = " ".replicate(spacesPerTab); 
			while(s.startsWith(spaces))
			{
				s = s[spaces.length..$]; 
				cnt++; 
			}
			s = "\t".replicate(cnt) ~ s; 
			return s; 
		} 
		
		return original.splitter('\n').map!(s => process(s)).join('\n'); //Todo: this is bad for strings
	} 
	
	string stripAllLines(string original)
	{ return original.splitter('\n').map!strip.join('\n'); } 
	
	/// Returns a null token positioned on to the end of the token array
	ref Token getNullToken(ref Token[] tokens)
	{
		static Token nullToken; 
		nullToken.source = "<NULL>"; 
		nullToken.pos = tokens.length ? tokens[$-1].endPos : 0; 
		return nullToken; 
	} 
	
	/// Safely access a token in an array
	ref Token getAny(ref Token[] tokens, size_t idx)
	{
		 //Todo: bad naming!
		return idx<tokens.length ? tokens[idx]
														 : tokens.getNullToken; 
	} 
	
	/// Safely access a token, skip comments.
	ref Token getNonComment(ref Token[] tokens, size_t idx)
	{
		 //no comment version
		foreach(ref t; tokens)
		{
			if(t.isComment)
			continue; 
			if(!idx)
			return t; 
			idx--; 
		}
		return tokens.getNullToken; 
	} 
	
	/// helper template to check various things easily
	bool isOp(string what)(ref Token[] tokens)
	{
		auto t(size_t idx=0)
		{ return tokens.getAny(idx); } 
		auto tNC(size_t idx=0)
		{ return tokens.getNonComment(idx); } 
		
		//first check the combinations with the reduntant first part
		static if(what == "mixin template")
		return tokens.isOp!"mixin" && tNC(1).isKeyword(kwtemplate); //Todo: op es kw legyen enum vagy legyen osszevonva. Bugoskohoz vezet, mert atfedesben van.
		
		//check keywords
		enum keywords = ["module", "import", "alias", "enum", "unittest", "this", "out", "struct", "union", "interface", "class", "if", "mixin", "template"]; 
		static foreach(k; keywords)
		static if(k == what)
		mixin(q{return t.isKeyword(kw$); }.replace("$", k)); 
		
		//check operators
		enum operators = [
			"{" : "curlyBracketOpen" , "(" : "roundBracketOpen" , "[" : "squareBracketOpen" ,
			"}" : "curlyBracketClose", ")" : "roundBracketClose", "]" : "squareBracketClose",
			";" : "semiColon", ":" : "colon", "," : "coma", "@" : "atSign", "~" : "complement", "!" : "not",
			"is" : "is", "in" : "in", "new" : "new", "delete" : "delete" 
		]; 
		
		static foreach(k, v; operators)
		static if(what == k)
		mixin(q{return t.isOperator(op$); }.replace("$", v)); 
		
		//combinations
		static if(what.among("//", "/+", "/*"))
		return t.isComment; 
		static if(what == "@(")
		return tokens.isOp!"@" && tNC(1).isOperator(opcurlyBracketOpen); 
		static if(what == "~this")
		return tokens.isOp!"~" && tNC(1).isKeyword(kwthis); 
		
		static if(what == "attribute")
		return t.isAttribute; 
	} 
	
	Token[][] splitTokens(string delim)(Token[] tokens, int level)
	{
		if(tokens.empty)
		return []; 
		
		enum delimMap = ["," : opcomma, ";" : opsemiColon, ":" : opcolon, "=" : opassign]; 
		enum op = delimMap[delim]; //Todo: ezt az egeszet lehuzni a token beazonositas gyokereig
		
		return tokens.split!((in t) => t.level == level && t.isOperator(op)); 
	} 
	
	/// Extracts the source code of a token range. Adds a newline if the last comment is a // comment
	string tokensToStr(in Token[] tokens, SourceCode code)
	{
		if(tokens.empty)
		return ""; 
		auto s = code.text[tokens[0].pos .. tokens[$-1].endPos]; //not safe
		if(tokens[$-1].isSlashSlasComment)
		s ~= "\n"; //Add a newline if the last comment needs it
		return s; 
	} 
	
	auto splitDeclarations(Token[] tokens, bool isStatements=false)
	{
		Token[][] res; 
		
		const level = tokens.baseLevel; 
		
		while(tokens.length)
		{
			
			//collect the comments first
			if(tokens[0].isComment)
			{
				res ~= [tokens.front]; 
				tokens.popFront; 
				continue; 
			}
			
			//search for the end of the declaration
			auto findDeclarationEnd()
			{
				bool ignoreColon = isStatements, isAssignExpr; 
				foreach(i, ref t; tokens)
				{
					if(t.level == level)
					{
						 //base level
						
						//update state flags first
						if(!isAssignExpr	&& t.among!"=")
						isAssignExpr = true; 
						if(!ignoreColon	&& t.among!"= import enum class interface")
						ignoreColon = true; 
						
						if(t.among!";")
						return i;  //';' is always an end marker
						
						if(!ignoreColon && t.among!":")
						return i; //':' is NOT always an end marker (->import, class,  =)
						
					}else if(t.level == level+1)
					{
						 //bracket level
						if(!isAssignExpr && t.among!"}")
						return i; //'}' means end if unless it's an assign expression.
					}
				}
				//raise("Unable to find end of declaration."); it's not an error in enum
				return tokens.length-1; 
			} 
			
			auto lastIdx = findDeclarationEnd; 
			res ~= tokens[0..lastIdx+1]; 
			tokens = tokens[lastIdx+1..$]; 
			
			//Todo: 'else' and ':' is handled later.
		}
		
		return res; 
	} 
	
	auto splitHeaderAndBlock(Token[] tokens)
	{
		enforce(tokens.length && tokens[$-1].among!"}", "Invalid input for splitHeaderAndBlock()"); 
		const level = tokens.baseLevel; 
		auto st = tokens.countUntil!(t => t.level==level+1 && t.source=="{"); 
		enforce(st>=0, "No {} block found: "~tokens.map!"a.source".join(' ')); 
		struct Res
		{ Token[] header, block; bool isSingleLine; } 
		return Res(tokens[0..st], tokens[st+1..$-1], tokens[st].line==tokens[$-1].line); 
	} 
	
	auto stripLeadingAttributesAndComments(ref Token[] tokens)
	{
		auto attrs = getLeadingAttributesAndComments(tokens); 
		tokens = tokens[attrs.length..$]; 
	} 
	
	auto getLeadingAttributesAndComments(Token[] tokens)
	{
		auto orig = tokens; 
		
		ref Token t()
		{ assert(tokens.length); return tokens[0]; } 
		void advance()
		{ assert(tokens.length); tokens = tokens[1..$]; } 
		void skipComments()
		{
			while(t.isComment)
			advance; 
		} 
		void skipBlock()
		{
			auto level = t.level; while(!t.among!")"(level))
			advance; advance; 
		} 
		
		while(tokens.length)
		{
			if(t.isComment)
			{
				  //comments
				advance; 
			}else if(t.among!"@")
			{
				advance; skipComments; 
				if(t.isIdentifier)
				{
							 //@UDA
					advance; skipComments; 
					if(t.among!"(")
					skipBlock; //@UDA(params)
				}else if(t.among!"(")
				{
							 //@(params)
					skipBlock; 
				}else
				{
					WARN("Garbage after @");  //Todo: it is some garbage, what to do with the error
					break; 
				}
			}else if(t.isAttribute)
			{
					  //attr
				advance; skipComments; 
				if(t.among!"(")
				skipBlock;  //attr(params)
			}else
			{
				break; //reached the end normally
			}
		}
		
		return orig[0..$-tokens.length]; 
	} 
	
	struct WhitespaceStats
	{
		int tabCnt; 
		int spaceCnt0, spaceCnt1, spaceCnt2, spaceCnt4, spaceCnt8, spaceCntOther; 
		
		private int lastSpaceCnt; 
		
		void addSpaceCnt(int spaceCnt)
		{
			const actDelta = abs(spaceCnt-lastSpaceCnt); 
			lastSpaceCnt = spaceCnt; 
			switch(actDelta)
			{
				case 0	: spaceCnt0++; break; 
				case 1	: spaceCnt1++; break; 
				case 2	: spaceCnt2++; break; 
				case 4	: spaceCnt4++; break; 
				case 8	: spaceCnt8++; break; 
				default	: spaceCntOther++; break; 
			}
		} 
		
		int detectIndentSize(int defaultSpaceCnt=4)
		{
			const idx = [tabCnt, spaceCnt1, spaceCnt2, spaceCnt4, spaceCnt8].maxIndex; 
			if(idx==0)
			return defaultSpaceCnt; 
			else return 1 << (idx-1).to!int; 
		} 
	} 
	
	
	class Tokenizer
	{
		//Todo: rewrite this tokenizer using StructureScanner
		public: 
			string fileName; 
			string text; 
			int pos, textLength, line, posInLine; 
			dchar ch; //actual character
			int skipCh; //size oh ch (1..4)
			Token[] res;   //should rename to tokens
		
			WhitespaceStats whitespaceStats; 
		
			void error(string s)
		{ throw new Exception(format("%s(%d:%d): Tokenizer error: %s", fileName, line, posInLine, s)); } 
		
			static bool isEOF	(dchar ch)
		{ return ch==0 || ch=='\x1A'; } 
			static bool isNewLine	(dchar ch)
		{ return ch=='\r' || ch=='\n'; } 
			static bool isLetter	(dchar ch)
		{ import std.uni; return isAlpha(ch) || ch=='_'; } //ch>='a' && ch<='z' || ch>='A' && ch<='Z' || ch=='_'; }
			static bool isDigit	(dchar ch)
		{ return ch>='0' && ch<='9'; } 
			static bool isOctDigit	(dchar ch)
		{ return ch>='0' && ch<='7'; } 
			static bool isHexDigit	(dchar ch)
		{ return ch>='0' && ch<='9' || ch>='a' && ch<='f' || ch>='A' && ch<='F'; } 
		
			void initFetch()
		{
			pos = posInLine = line = skipCh = 0; 
			textLength = text.length.to!int; 
			
			fetch; 
		} 
		
			void fetch()
		{
			pos += skipCh; posInLine += skipCh; 
			if(pos<textLength)
			{
				size_t nextPos = pos; 
				//print("decoding at", pos);
				ch = decode!(Yes.useReplacementDchar)(text, nextPos); 
				skipCh = cast(int)nextPos - pos; 
				//print(">pos", pos, "char", ch, "skipCh", skipCh);
			}else
			{
				ch = 0;  //eof is ch
			}
		} 
		
			void fetch(int n)
		{
			for(int i=0; i<n; ++i)
			fetch; 
		} //Todo: atirni ezeket az int-eket size_t-re es benchmarkolni.
		
			dchar peek(uint n=1)
		{
			size_t p = pos; 
			dchar res = 0; 
			foreach(i; 0..n+1)
			{
				if(p<text.length)
				{ res = decode!(Yes.useReplacementDchar)(text, p); }else
				break; 
			}
			return res; 
		} 
		
			string fetchIdentifier()
		{
			string s; 
			if(isLetter(ch))
			{
				s ~= ch; fetch; 
				while(isLetter(ch) || isDigit(ch))
				{ s ~= ch; fetch; }
			}
			return s; 
		} 
		
			void incLine()
		{ line++;  posInLine = 0; } 
		
			int	 expectHexDigit(dchar ch)
		{
			if(isDigit(ch))
			return ch-'0'; if(ch>='a' && ch<='f')
			return ch-'a'; if(ch>='A' && ch<='F')
			return ch-'A'; error(`Hex digit expected instead of "%s".`.format(ch)); return -1; 
		} 
			int	 expectOctDigit(dchar ch)
		{
			if(isOctDigit(ch))
			return ch-'0'; error(`Octal digit expected instead of "%s".`.format(ch)); return -1; 
		} 
		
			bool isKeyword(string s)
		{ return kwLookup(s)>=0; } 
		
			void skipLineComment()
		{
			fetch; 
			while(1)
			{
				fetch; 
				if(isEOF(ch) || isNewLine(ch))
				break; //EOF of NL
			}
		} 
		
			void skipNewLineOnce()
		{
					 if(ch=='\r')
			{
				fetch; if(ch=='\n')
				fetch; incLine; 
			}
			else if(ch=='\n') {
				fetch; if(ch=='\r')
				fetch; incLine; 
			}
		} 
		
			void skipNewLineMulti()
		{
			while(1)
			{
						 if(ch=='\r')
				{
					fetch; if(ch=='\n')
					fetch; incLine; 
				}
				else if(ch=='\n') {
					fetch; if(ch=='\r')
					fetch; incLine; 
				}
				else break; 
			}
		} 
		
			void skipBlockComment()
		{
			fetch; 
			while(1)
			{
				fetch; 
				if(isEOF(ch))
				return; //error("BlockComment is not closed properly."); //EOF
				skipNewLineMulti; 
				if(ch=='*' && peek=='/')
				{
					fetch; fetch; 
					break; 
				}
			}
		} 
		
			void skipNestedComment()
		{
			fetch; 
			int cnt = 1; 
			while(1)
			{
				fetch; 
				if(isEOF(ch))
				return; //error("NestedComment is not closed properly."); //EOF
				skipNewLineMulti; 
				if(ch=='/' && peek=='+')
				{ fetch; cnt++; }else if(ch=='+' && peek=='/')
				{
					fetch; cnt--; 
					if(cnt<=0)
					{ fetch; break; }
				}
			}
		} 
		
			void skipSpaces()
		{
			while(1)
			{
				switch(ch)
				{
					default: return; 
					case ' ': case '\x09': case '\x0B': case '\x0C': { fetch; continue; }
				}
			}
		} 
		
			void skipSpacesAfterNewLine()
		{
			int spaceCnt=0; 
			while(ch==' ')
			{ fetch; spaceCnt++; }; 
			whitespaceStats.addSpaceCnt(spaceCnt); 
		} 
		
			bool skipWhiteSpaceAndComments() //returns true if eof
		{
			 //Todo: __EOF__ handling
			while(1)
			{
				switch(ch)
				{
					default: { return false; }
					case '\x00': case '\x1A': {
						 //EOF
						return true; 
					}
					case '\x09': {
						 //tab
						fetch; 
						whitespaceStats.tabCnt++; 
						break; 
					}
					case ' ', '\x0B', '\x0C': fetch; break; //whitespace
					
					case '\r': /+NewLine1+/ fetch; 	 if(ch=='\n')
					fetch; 	 incLine; 	 skipSpacesAfterNewLine; 	 break; 
					case '\n': /+NewLine2+/ fetch; 	 if(ch=='\r')
					fetch; 	 incLine; 	 skipSpacesAfterNewLine; 	 break; 
					
					case '/': {
						 //comment
						switch(peek)
						{
							default: return false; 
							case '/': newToken(TokenKind.comment); 	 skipLineComment; 	finalizeToken; break; 
							case '*': newToken(TokenKind.comment); 	 skipBlockComment; 	finalizeToken; break; 
							case '+': newToken(TokenKind.comment); 	 skipNestedComment; 	finalizeToken; break; 
						}
						break; 
					}
				}
			}
		} 
		
			void newToken(TokenKind kind)
		{
			Token tk; 
			tk.kind = kind; 
			tk.pos = pos; 
			tk.line = line; 
			tk.posInLine = posInLine; 
			
			if(res.empty)
			{ tk.preWhite = pos; }else
			{
				tk.preWhite = pos-res[$-1].endPos; 
				res[$-1].postWhite = tk.preWhite; 
			}
			
			res ~= tk; 
		} 
		
			void finalizeToken()
		{
			Token *t = &res[$-1]; 
			t.length = pos-t.pos; 
			t.source = text[t.pos..pos]; 
			
			//print(t.line+1, t.posInLine+1);
		} 
		
			ref Token lastToken()
		{ return res[$-1]; } 
		
			void removeLastToken()
		{ res.length--; } 
		
			void seekToEOF()
		{ pos = textLength; ch = 0; } 
		
			void revealSpecialTokens()
		{
			with(lastToken)
			{
				if(kwIsSpecialKeyword(id))
				{
					switch(id)
					{
						default	: 	{ error("Unhandled keyword specialtoken: "~source); break; }
						case kw__EOF__	: 	{ seekToEOF; removeLastToken; break; }
						case kw__TIMESTAMP__	: 	{ kind = TokenKind.literalString; data = now.text; break; }
						case kw__DATE__		: 	{ kind = TokenKind.literalString; data = now.dateText; break; }
						case kw__TIME__		: 	{ kind = TokenKind.literalString; data = now.timeText; break; }
						case kw__VENDOR__	: 	{ kind = TokenKind.literalString; data = "realhet"; break; }
						case kw__VERSION__		: 	{ kind = TokenKind.literalInt; data = CompilerVersion; break; }
						case kw__FILE__	: 	{ import 	std.path; kind = TokenKind.literalString; data = baseName(fileName); break; }
						case kw__FILE_FULL_PATH__		: 	{ kind = TokenKind.literalString; data = fileName; break; }
							//Todo: Ez kurvara nem igy megy: A function helyen kell ezt meghivni.
						case kw__LINE__	: 	{ kind = TokenKind.literalInt; data = line+1; break; }
						case kw__MODULE__	: 	{ kind = TokenKind.literalString; data = "module"; break; }//TODO
						case kw__FUNCTION__	: 	{ kind = TokenKind.literalString; data = "function"; break; }//TODO
						case kw__PRETTY_FUNCTION__	: 	{ kind = TokenKind.literalString; data = "pretty_function"; break; }//TODO
					}
				}
				else if(kwIsOperator(id))
				{
					switch(id)
					{
						default: { error("Unhandled keyword operator: "~source); break; }
						case kwin, kwis, kwnew: {
							kind = TokenKind.operator; 
							id = opParse(source); 
							if(!id)
							error("Cannot lookup keyword operator."); 
							break; 
						}
					}
				}
			}
		} 
		
			void parseIdentifier()
		{
			newToken(TokenKind.identifier); 
			
			fetch; 
			while(isLetter(ch) || isDigit(ch))
			fetch; 
			
			finalizeToken(); 
			
			with(lastToken)
			{
				 //set tokenkind kind
				
				//is it a keyword?
				int kw = kwLookup(source); 
				if(kw)
				{
					kind = TokenKind.keyword; 
					id = kw; 
					revealSpecialTokens; //is it a special keyword of operator?
				}
			}
		} 
		
			string parseEscapeChar()
		{
			fetch; 
			switch(ch)
			{
				default: { error(format(`Invalid char in escape sequence "%s" hex:%d`, ch, ch)); return ""; }
				case 	'\'', '\"', '?', '\\', '/': { auto res = to!string(ch); fetch; return res; }
				case 'a': { fetch; return "\x07"; }
				case 'b': { fetch; return "\x08"; }
				case 'f': { fetch; return "\x0C"; }
				case 'n': { fetch; return "\x0A"; }
				case 'r': { fetch; return "\x0D"; }
				case 't': { fetch; return "\x09"; }
				case 'v': { fetch; return "\x0B"; }
				case 'x': {
					fetch; //hexString is deprecated.  -> std.conv.hexString!
					int x = expectHexDigit(ch); fetch; 
					x = (x<<4) + expectHexDigit(ch); fetch; 
					return to!string(cast(char)x); 
				}
				case '0': ..case '7': {
					int o; 
					o = expectOctDigit(ch); fetch; 
					if(isOctDigit(ch))
					{
						o = (o<<3) + expectOctDigit(ch); fetch; 
						if(isOctDigit(ch))
						{ o = (o<<3) + expectOctDigit(ch); fetch; }
					}
					return to!string(cast(char)o); 
				}
				case 'u': case 'U': {
					int cnt = ch=='u' ? 4 : 8; 
					fetch; 
					int u;  for(int i=0; i<cnt; ++i)
					{ u = (u<<4)+expectHexDigit(ch); fetch; }
					return to!string(cast(dchar)u); 
				}
				case '&': {
					//named character entries
					fetch; 
					auto s = fetchIdentifier; 
					if(ch!=';')
					error(`NamedCharacterEntry must be closed with ";".`); 
					fetch; 
					auto u = nceLookup(s); 
					if(!u)
					error(`Unknown NamedCharacterEntry "`~s~`".`); 
					//Todo: this should be only a warning, not a complete failure
					
					return to!string(u); 
				}
			}
		} 
		
			void parseStringPosFix()
		{
			if(ch=='c' || ch=='w' || ch=='d')
			fetch; 
		} 
		
			void parseWysiwygString(bool handleEscapes=false, bool onlyOneChar=false)
		{
			newToken(TokenKind.literalString); 
			dchar ending; 
			if(ch=='r')
			{ ending = '"'; fetch; fetch; }
			else { ending = ch; fetch; }
			string s; 
			int cnt; 
			while(1)
			{
				cnt++; 
				if(isEOF(ch))
				error("Unexpected EOF in a StringLiteral"); 
				if(ch==ending)
				{ fetch; break; }
				if(isNewLine(ch))
				{ s ~= '\n'; skipNewLineOnce; continue; }
				if(handleEscapes && ch=='\\')
				{ s ~= parseEscapeChar; continue; }
				s ~= ch;  fetch; 
			}
			parseStringPosFix; 
			finalizeToken; 
			lastToken.data = s; 
			
			//this check should be optional, so it can process javascript as well
			if(onlyOneChar && cnt!=2)
			error("Character constant must contain exactly one character."); 
		} 
		
			void parseDoubleQuotedString()
		{ parseWysiwygString(true); } 
			void parseLiteralChar()
		{ parseWysiwygString(true, true); } 
		
		
			void parseDelimitedString()
		{
			newToken(TokenKind.literalString); 
			fetch; fetch; //q"..."
			
			string s; 
			if(isLetter(ch))
			{
				 //identifier ending
				string ending = fetchIdentifier ~ `"`; 
				if(!isNewLine(ch))
				error("Delimited string: there must be a NewLine right after the identifier."); 
				skipNewLineOnce; 
				
				while(1)
				{
					if(isEOF(ch))
					error("Unexpected EOF in a DelimitedString."); 
					
					if(isNewLine(ch))
					{
						skipNewLineOnce; 
						s ~= '\n'; 
						continue; 
					}
					
					if(posInLine==0)
					{
						bool found = true;  foreach(idx, c; ending)
						if(peek(cast(int)idx)!=c)
						{ found = false; break; }
						if(found)
						{
							fetch(cast(int)ending.length-1); //not including ending "
							break; 
						}
					}
					
					s ~= ch;  fetch; 
				}
			}else
			{
				 //single char ending
				/+
					Todo: Nesting is not handled properly (not handlet at all):  
					These should give an error: q"(foo(xxx)"  q"/foo/xxx/"
					But this should compile: q"((foo")"xxx)" 
				+/
				
				dchar ending; 
				switch(ch)
				{
					case '[': ending = ']'; break; 
					case '<': ending = '>'; break; 
					case '(': ending = ')'; break; 
					case '{': ending = '}'; break; 
					default: 
						if(ch.inRange(' ', '~'))
					ending = ch; 
					else error(`Invalid char "%s" used as delimiter in a DelimitedString`.format(ch)); 
				}
				fetch; 
				while(1)
				{
					if(isEOF(ch))
					error("Unexpected EOF in a DelimitedString."); 
					if(ch==ending && peek=='"')
					{ fetch; break; }
					if(isNewLine(ch))
					{ s ~= '\n'; skipNewLineOnce;  continue; }
					s ~= ch;  fetch; 
				}
			}
			
			if(ch!='"')
			error(`Expecting an " at the end of a DelimitedString instead of "%s".`.format(ch)); 
			fetch; 
			
			parseStringPosFix; 
			finalizeToken; 
			lastToken.data = s; 
		} 
		
			string parseInteger(int base)
		{
			string s; 
			if(base==10)
			{
				while(1)
				{
					if(isDigit(ch))
					{ s ~= ch; fetch; continue; }
					if(ch=='_')
					{ fetch; continue; }
					break; 
				}
			}else if(base==2)
			{
				while(1)
				{
					if(ch=='0' || ch=='1')
					{ s ~= ch; fetch; continue; }
					if(ch=='_')
					{ fetch; continue; }
					break; 
				}
			}else if(base==16)
			{
				while(1)
				{
					if(isHexDigit(ch))
					{ s ~= ch; fetch; continue; }
					if(ch=='_')
					{ fetch; continue; }
					break; 
				}
			}
			
			return s; 
		} 
		
			string expectInteger(int base)
		{
			auto s = parseInteger(base); 
			if(s is null)
			error("A number was expected (in base:%d).".format(base)); 
			return s; 
		} 
		
		/+
			deprecated void parseHexString(){
					newToken(TokenKind.literalString);
					fetch; fetch;
					bool phase;  string s;  int act;
					while(1){
						//EXTRA: Comments can be placed into hex strings.
						if(skipWhiteSpaceAndComments) error("Unexpected EOF in a HexString.");
						if(ch=='"') { fetch; break; }
						if(isHexDigit(ch)){
							int d = expectHexDigit(ch); fetch;
							if(!phase){
								act = d<<4;
							}else{
								act |= d;
								s ~= cast(char)act;
							}
							phase = !phase;
							continue;
						}
						error(`Invalid char in hex string literal: "%s"`.format(ch));
					}
					if(phase) error("HexString must contain an even number of digits.");
					parseStringPosFix;
					finalizeToken;
					lastToken.data = s;
				}
		+/
		
			void parseNumber()
		{
			
			ulong toULong(string s, int base)
			{
				ulong a; 
				if(base ==	2)
				foreach(ch;	s)
				{ a <<=  1; 	 a += ch-'0'; }else if(base == 10)
				foreach(ch; s)
				{ a *=  10; 	 a += ch-'0'; }else if(base == 16)
				foreach(ch; s)
				{
					 a <<=	4; 	 a += ch>='a' ? ch-'a'+10 :
					ch>='A' ?	ch-'A'+10 : ch-'0'; 
				}
				return a; 
			} 
			
			newToken(TokenKind.literalInt); 
			
			bool isFloat = false; 
			int base = 10; //get base
			string whole, fractional, exponent; 
			int expSign = 1; 
			
			//parse float header
			if(ch=='0')
			{
				dchar ch1 = peek; 
				if(ch1=='x' || ch1=='X')
				base = 16; else if(ch1=='b' || ch1=='B')
				base = 2; 
				if(base!=10)
				fetch(2); //skip the header
			}
			
			//parse fractional part
			bool exponentDisabled; 
			if(ch=='.' && peek!='.' && !isLetter(peek))
			{
				 //the number starts with a point
				whole = "0"; 
				isFloat = true;  fetch;  fractional = expectInteger(base); 
			}else
			{
				 //the number continues with a point
				whole = expectInteger(base); 
				if(ch=='.')
				{
					bool isNextDigit = isDigit(peek); 
					if(base==16)
					isNextDigit |= isHexDigit(peek); 
					if(isNextDigit)
					{
						isFloat = true; fetch;  fractional = parseInteger(base); //number is optional.
						if(fractional is null)
						exponentDisabled = true; 
					}
				}
			}
			
			//parse optional exponent
			if(!exponentDisabled)
			if(
				(base<=10 && (ch=='e' || ch=='E'))
						 ||(base<=16 && (ch=='p' || ch=='P'))
			)
			{
				isFloat = true; 
				fetch; 
				if(ch=='-')
				{ fetch; expSign = -1; }else if(ch=='+')
				fetch; //fetch expsign
				exponent = expectInteger(10); 
			}
			
			if(isFloat)
			{
				 //assemble float
				//process float postfixes
				int size = 8; 
				if(ch=='f' || ch=='F')
				{ fetch; size = 4; }
				else if(ch=='L') { fetch; size = 10; }
				
				enum isImag = false; //imaginary numbers are no longer supported.
				//if(ch=='i')            { fetch; isImag = true; }
				//Note: LDC2 -verrors-context: Imaginary numbers can generate deprecation message without a source code location, then the compiler crashes when attempting to generate a verrors-context for that.
				
				//put it together
				real rbase = base; 
				real num = toULong(whole, base); 
				if(fractional !is null)
				num += toULong(fractional, base)*(rbase^^(-cast(int)fractional.length)); 
				if(exponent !is null)
				num *= to!real(base==10?10:2)^^(expSign*to!int(toULong(exponent, 10))); 
				
				//place it into the correct type
				Variant v; 
				if(isImag)
				{
					/+
						if(size== 4) v = 1.0i * cast(float)num; else
										if(size== 8) v = 1.0i * cast(double)num; else
																 v = 1.0i * cast(real)num;
					+/
				}else
				{
					if(size== 4)
					v = cast(float) num; else if(size== 8)
					v = cast(double) num; else
					v = cast(real) num; 
				}
				
				finalizeToken; 	lastToken.data = v; 
			}else
			{
				 //assemble	integer
				ulong num = toULong(whole, base); 
				
				//fetch posfixes
				bool isLong, isUnsigned; 
				if(ch=='L')
				{ fetch; isLong = true; }
				if(ch=='u' || ch=='U')
				{ fetch; isUnsigned = true; }
				if(!isLong && ch=='L')
				{ fetch; isLong = true; }
				
				Variant v; 
				if(!isLong && !isUnsigned)
				{
					 //no postfixes
					if(num<=					     0x7FFF_FFFF)
					v = cast(int)num; else if(num<=					     0xFFFF_FFFF && base!=10)
					v = cast(uint)num; else if(
						num<=0x7FFF_FFFF_FFFF_FFFF           //hex/bin can be unsigned too to use the smallest size as possible
					)
					v = cast(long)num; 
					else v = num; 
				}else if(isLong && isUnsigned)
				{
					 //UL
					v = num; 
				}else if(isLong)
				{
					 //L
					if(num<=0x7FFF_FFFF_FFFF_FFFF)
					v = cast(long)num; 
					else v = num; 
				}else
				{
					 //U
					if(num<=	0xFFFF_FFFF)
					v = cast(uint)num; 
					else v = num; 
				}
				
				finalizeToken;  lastToken.data = v; 
			}
		} 
		
			bool tryParseOperator()
		{
			int len; 
			auto opId = opParse(text[pos..$], len); 
			if(!opId)
			return false; 
			
			newToken(TokenKind.operator); 
			fetch(len); 
			finalizeToken; 
			lastToken.id = opId; 
			
			return true; 
		} 
		
			string parseFilespec() //used in #line specialSequence
		{
			parseWysiwygString; 
			auto res = to!string(lastToken.data); 
			removeLastToken; 
			return res; 
		} 
		
		public: 
			//returns the error or ""
			string tokenize(in string fileName, in string text, out Token[] tokens, WhitespaceStats* whitespaceStats = null)
		{
			auto enc = encodingOf(text); 
			enforce(enc==TextEncoding.UTF8, "Tokenizer only works on UTF8 input. ("~enc.text~" detected)"); 
			
			this.fileName = fileName; 
			this.text = text; 
			
			initFetch; 
			
			res = []; 
			string errorStr; 
			try
			{
				while(1)
				{
					if(skipWhiteSpaceAndComments)
					break; //eof reached
					switch(ch)
					{
						case 'a': ..case 'z':   case 'A': ..case 'Z':   case '_': 
							{
							dchar nc = peek; 
							if(nc=='"')
							{
								if(ch=='r')
								{ parseWysiwygString; break; }
								if(ch=='q')
								{ parseDelimitedString; break; }
								//deprecated if(ch=='x'){ parseHexString; break; }
								//Todo: x"" hexString can be an addon in the IDE.
							}else if(nc=='{')
							{
								if(ch=='q')
								{ tryParseOperator; break; }
							}
							parseIdentifier; 
							break; 
						}
							
						case '"': { parseDoubleQuotedString; break; }
						case '`': { parseWysiwygString; break; }
						case '\'': { parseLiteralChar; break; }
						case '0': ..case '9': { parseNumber; break; }
						case '.': {
							if(isDigit(peek))
							{ parseNumber; break; }
							goto default; //operator
						}
						case '#': {
							//Special token sequences
							
							/*
								This #line can broke the codeeditor. Rather disable it
								if(text[pos..$].startsWith("#line")){ //lineNumber/fileName override
									fetch("#line".length.to!int);  skipSpaces;
									this.line = to!int(expectInteger(10))-2;  skipSpaces;
									if(ch=='"'){ this.fileName = parseFilespec;  skipSpaces;  }
									if(!isNewLine(ch)) error("NewLine character expected after #line SpecialTokenSequence.");
								
									break;
								}
							*/
							if(text[pos..$].startsWith("#define"))
							{
								 //Todo: highlight #define macros
							}
							
							goto default; //operator
						}
						default: {
							if(tryParseOperator)
							continue; 
							if(isLetter(ch))
							{ parseIdentifier; continue; }//identifier with special letters
							//cannot identify it at all
							error(format("Invalid character [%s] hex:%x", ch, ch)); break; 
						}
					}
				}
			}catch(Throwable o)
			{ errorStr = o.toString; }
			
			//set the last postWhite counter
			if(res.length)
			res[$-1].postWhite = pos - res[$-1].endPos; 
			
			tokens = res; 
			
			if(whitespaceStats)
			*whitespaceStats = this.whitespaceStats; 
			
			return errorStr; 
		} 
		
	} 
	
	
	
	int highlightPrecedenceOf(string op, bool isUnary)
	{
			bool isBinary = !isUnary; 
		
		/*
			  if(op==";")return 1;
				if(op=="..")return 2;
				if(op==",")return 3;
				if(op=="=>")return 4;
				if(op=="=" || op=="-=" || op=="+=" || op=="<<=" || op==">>=" || op==">>>=" || op=="*=" || op=="/=" || op=="%=" || op=="^=" || op=="^^=" || op=="~=")return 5;
				if(op=="?" || op==":")return 6;
				if(op=="||")return 7;
				if(op=="&&")return 8;
				if(op=="|")return 9;
				if(op=="^")return 10;
				if(op=="&")return 11;
				if(op=="==" || op=="!=" || op==">" || op=="<" || op==">=" || op=="<=" || op=="!>" || op=="!<" || op=="!<=" || op=="!>=" || op=="<>" || op=="!<>" || op=="<>="  || op=="!<>="
					||op=="is" || op=="in")return 12; //Todo: !is !in
				if(op=="<<" || op==">>" || op==">>>")return 13;
				if(isBinary) if(op=="+" || op=="-" || op=="~")return 14;
				if(isBinary) if(op=="*" || op=="/" || op=="%")return 15;
			//no unary
				if(op=="^^")return 16;
				if(op=="." || op=="(" || op==")" || op=="[" || op=="]")return 17;
		*/
		
			return 0; 
		
		//if(op=="!" && !isUnary) return 15;
		//if(op=="=>") return 14.5;
	} 
	
	private ushort calcHierarchyWord(const Token t)
	{
		if(t.isComment)
		return 0; 
		
		int h = t.level | 0x2000; //isToken
		
		return cast(ushort)h; 
	} 
	
	private ushort spreadHierarchyWord(ushort h, bool st, bool en)
	{
		if(!h)
		return 0; 
		
		if(st)
		h |= 0x4000; //isTokenBegin
		if(en)
		h |= 0x8000; //isTokenEnd
		
		return h; 
	} 
	
	struct TokenizeResult
	{
		Token[] tokens; 
		string error; 
		ubyte[] syntax; 
		ushort[] hierarchy; 
		string bigComments; 
	} 
	
	auto tokenize2(string src, string fileName="", bool raiseError=true)
	{
		 //it does the tokenizing and syntax highlighting
		TokenizeResult res; 
		
		res.error = tokenize(fileName, src, res.tokens); 
		enforce(!raiseError || res.error=="", "Tokenizer error: "~res.error); 
		
		res.syntax.length	= src.length; 
		res.hierarchy.length	= src.length; 
		
		auto bigTmp = new char[2048]; 
		syntaxHighLight(fileName, res.tokens, src.length, res.syntax.ptr, res.hierarchy.ptr, bigTmp.ptr, cast(int)bigTmp.length); 
		
		res.bigComments = bigTmp.ptr.toStr; 
		return res; 
	} 
	
	//Todo: ezt a kibaszottnagy mess-t rendberakni it fent
	
	
	
	string syntaxHighLight(string fileName, Token[] tokens, size_t srcLen, ubyte* res, ushort* hierarchy, char* bigComments, int bigCommentsLen) //SyntaxHighlight ////////////////////////////
	{
		string errors; 
		
		//Todo: a delphis } bracket pa'rkereso is bugos: a stringekben levo {-en is megall.
		//Todo: ezt az enumot kivinni es ubye tipusuva tenni, osszevonni
		enum 
		{
			 skWhiteSpace, skSelected, skFoundAct, skFoundAlso, skNavLink, skNumber, skString, skKeyword, skSymbol, skComment,
					skDirective, skIdentifier1, skIdentifier2, skIdentifier3, skIdentifier4, skIdentifier5, skIdentifier6, skLabel,
					skAttribute, skBasicType, skError, skBinary1 
		} 
		
		//clear
		res[0..srcLen]	= 0; 
		hierarchy[0..srcLen]	= 0; 
		
		//nested functs
		void fill(const Token t, ubyte cl)
		{
			auto h = calcHierarchyWord(t); 
			for(int j=0; j<t.length; j++)
			{
				res[t.pos+j] = cl; 
				hierarchy[t.pos+j] = spreadHierarchyWord(h, j==0, j==t.length-1); 
			}
		} 
		
		void overrideSyntaxHighLight(Token[] tokens)
		{
			//detect language
			string lang; 
			foreach(t; tokens)
			{
				if(t.kind==TokenKind.identifier)
				{
					if(isGLSLInstruction(t.source))
					{ lang="GLSL"; break; }
					if(isGCNInstruction (t.source))
					{ lang="GCN"; break; }
				}
			}
			
			if(lang=="GLSL")
			{
				foreach(t; tokens)
				{
					ubyte cl = GLSLInstructionKind(t.source); 
																 //0:do nothing, 1:keyword, 2:typeQual,  3:types,     4:values,    5:functs,      6:vars
					static ubyte[] remap = [0,            skKeyword, skAttribute, skBasicType, skBasicType, skIdentifier5, skIdentifier6]; 
					if(cl)
					fill(t, remap[cl]); 
				}
			}else if(lang=="GCN")
			{
				foreach(t; tokens)
				{
					ubyte cl = GCNInstructionKind(t.source); 
										 //vector, scalar, misc
					static ubyte[] remap2 = [0,   skIdentifier6, skIdentifier5, skIdentifier4]; //Todo: GCN_options
					if(cl)
					fill(t, remap2[cl]); 
				}
			}
		} 
		
		bool nextIdIsAttrib; 
		string[] nesting; 
		int[] nestingOpeningIdx; 
		int tokenStringLevel; 
		
		string[int] bigCommentsMap; 
		int lastBigCommentHeaderLine = -1; 
		
		string stripSlashes(string s)
		{
			s = s.strip; 
			while(s.startsWith('/'))
			s = s[1..$  ]; 
			while(s.endsWith  ('/'))
			s = s[0..$-1]; 
			return s.strip; 
		} 
		
		foreach(idx, ref t; tokens)
		with(TokenKind)
		{
			ubyte cl; 
			
			//detect big comments
			enum bigCommentMinLength = 30; 
			enum bigCommentMinSlashCount = 20; 
			enum bigCommentEnding = "/".replicate(bigCommentMinSlashCount); 
			if(t.isComment && t.source.length>bigCommentMinLength && t.source.startsWith("//"))
			{
				auto s = t.source.strip; 
				if(s.all!q{a=='/'})
				{ lastBigCommentHeaderLine = t.line; }else if(s.endsWith(bigCommentEnding))
				{
					//take '/'s off of both sides
					bigCommentsMap[t.line] = stripSlashes(s); 
				}else if(t.line==lastBigCommentHeaderLine+1 && s.startsWith("//") && s.endsWith("//"))
				{ bigCommentsMap[t.line] = "!"~stripSlashes(s); }
			}
			
			//nesting level calculation
			if(t.isHierarchyOpen)
			{
				nesting ~= t.source; 
				nestingOpeningIdx ~= cast(int)idx; //Todo: normalis nevet talalni ennek, vagy bele egy structba
				
				if(nesting.back=="q{")
				tokenStringLevel++; 
			}
			
			t.level = cast(int)nesting.length; 
			t.isTokenString = tokenStringLevel>0; 
			
			if(chkClear(nextIdIsAttrib) && t.kind==identifier)
			{ cl = skAttribute; }else
			switch(t.kind)
			{
				default: break; 
				case unknown		: cl = skError; break; 
				case comment		: cl = skComment; break; 
				case identifier	: cl = skIdentifier1; break; 
				case keyword	: 	{
					with(KeywordCat)
					switch(kwCatOf(t.source))
					{
						case Attribute	: cl = skAttribute; break; 
						case Value	: cl = skBasicType; break; 
						case BasicType	: cl = skBasicType; break; 
						case UserDefiniedType	: cl = skKeyword; break; 
						case SpecialFunct	: cl = skAttribute; break; 
						case SpecialKeyword	: cl = skKeyword; break; 
						default	: cl = skKeyword; break; 
					}
					
					break; 
				}
				case special		: 	break; 
				case operator		: {
							 if(t.source=="@")
					{ cl = skAttribute; nextIdIsAttrib = true; }
					else if(t.source=="#") { cl = skAttribute; nextIdIsAttrib = true; }
					else if(t.source=="q{") cl = skString; 
					else if(t.source[0]>='a' && t.source[0]<='z') cl = skKeyword; 
					else cl = skSymbol; 
					
					break; 
				}
				
				case literalString, literalChar: cl = skString; break; 
				case literalInt, literalFloat: cl = skNumber; break; 
			}
			
			
			//process nesting.closing errors
			if(t.isHierarchyClose)
			{
				string opening, closing; 
				if(!nesting.empty)
				opening = nesting[$-1]; 
				
						 if(opening=="{")
				closing = "}"; 
				else if(opening=="q{") closing = "}"; 
				else if(opening=="[") closing = "]"; 
				else if(opening=="(") closing = ")"; 
				
				if(t.source==closing)
				{
					if(opening=="q{")
					{
						cl = skString; 
						overrideSyntaxHighLight(tokens[nestingOpeningIdx[$-1]+1..idx]); 
					}
					
					//advance
					if(nesting.back=="q{")
					tokenStringLevel--; 
					nesting = nesting[0..$-1]; 
					nestingOpeningIdx = nestingOpeningIdx[0..$-1]; 
				}else
				{
					//nesting error
					cl = skError; 
					if(!nestingOpeningIdx.empty)
					fill(tokens[nestingOpeningIdx[$-1]], skError); 
					errors ~= format!"%s(%s,%s) Error: Bad nesting bracket.\n"(fileName, t.line+1, t.posInLine+1); 
				}
			}
			
			//fill it with the style
			fill(t, cl); 
		}
		
		
		foreach_reverse(i; nestingOpeningIdx)
		{
			fill(tokens[i], skError); 
			errors ~= format!"%s(%s,%s) Error: Missing closing bracket.\n"(fileName, tokens[i].line+1, tokens[i].posInLine+1); 
		}
		
		bigCommentsMap.rehash; //Todo: revisit strings
		auto sBigComments = bigCommentsMap.byKeyValue.map!(a => format(`%s:%s`, a.key, a.value)).join("\r\n"); 
		sBigComments.length = min(sBigComments.length, bigCommentsLen); 
		bigComments[0..sBigComments.length] = sBigComments[]; 
		bigComments[sBigComments.length] = '\0'; 
		
		return errors.strip; 
	} 
	
	//GPU text editor format
	
	
	////////////////////////////////////////////////////////////////////////////////
	
	//Todo: rendberakni a commenteket
	//Todo: unittest
	
	/+
		void main(string[] args)
		{
		
			string s = q"END
				__LINE__ __FILE__
				a = b+c;
		
				/+/+nested comment+/+//*block comment*///line comment
				identifier case __FILE__
		
				r"wysiwygString1"c`wysiwygString2`w"doubleQuotedString"d //strings with optional posfixes
				x"40 /*hello*/ 41" //hex string with a comment
				'\u0040' '\u0177' "\U00000177\u03C0\x1fa\'a\b\b" //unicode chars
				"\&gt;\&amp;" //named character entries
		
				__DATE__ __TIME__ __TIMESTAMP__ __VENDOR__ __VERSION__ __FILE__ __LINE__ __DATETIME__
		
				0 1 12
				0.1 .1 1.
				0.12 .12 12.
				1e10 1e-10
				1.e30f
				11.5i
				0b11.1e1L
				0xff.0p-1
		
				//usual decimal notation (int, long, long ulong)
				2_147_483_647
				4_294_967_295
				9_223_372_036_854_775_807
				18_446_744_073_709_551_615
				//decimal with suffixes (long ulong uint ulong ulong
				9_223_372_036_854_775_807L
				18_446_744_073_709_551_615L
				4_294_967_295U
				9_223_372_036_854_775_807U
				4Lu
				//hex without suffix (int uint long, ulong)
				0x7FFF_FFFF
				0x8000_0000
				0x7FFF_FFFF_FFFF_FFFF
				0x8000_0000_0000_0000
		
				__LINE__
				__LINE__
				#line 6
				__LINE__
				__LINE__
				#line 66 "c:\override.d"
				__LINE__
				__LINE__ __FILE__
		
				//__EOF__
		
				q{tokenstring}
				q"{delimited{string}}"
		END";
		
		
		
			s ~= `q"AHH
		another delimited string
		AHH"
		`;//Note: it bugs in DMD: restarts the string from this string and adds another newline at the end.
		
			Tokenizer t;
			auto tokens = t.tokenize("testFileName.d", s);
		
			foreach(tk; tokens)writeln(format("%-14s %-32s %-20s %s", tk.kind, tk.source, to!string(tk.data.type), to!string(tk.data)));
			writeln("done");
		
		//writeln(s);
		
		//todo: optional string postfixes
		}
	+/
	
	//JSON Support //////////////////////////////////////////////////
	
	//discovers field, the start of each element in a json array or a json map
	void discoverJsonHierarchy(ref Token[] tokens, string fileName="json_text")
	{
		if(tokens.empty)
		return; 
		
		int level = 0; 
		int[] expectStack; 
		
		foreach(ref t; tokens)
		{
			if(t.kind == TokenKind.operator)
			{
				switch(t.id)
				{
					case opsquareBracketOpen: case opcurlyBracketOpen: {
							t.level = level; 
							level += 1; 
						
							expectStack ~= t.id + 1; //closer op == opener op + 1
						break; 
					}
					case opsquareBracketClose: case opcurlyBracketClose: {
							if(expectStack.empty)
						t.raiseError("Unexpected closing token.", fileName); 
							if(expectStack[$-1] != t.id)
						t.raiseError("Mismatched closing token.", fileName); 
							expectStack.popBack; 
						
							level -= 1; 
							t.level = level; 
						break; 
					}
					case opcomma: {
							t.level = level - 1; 
						break; 
					}
					case opcolon: case opsub: {
							t.level = level; 
						break; 
					}
					default: t.raiseError("Invalid symbol", fileName); 
				}
			}else
			{
				if(
					t.kind.among(TokenKind.literalString, TokenKind.literalInt, TokenKind.literalFloat)
								||(t.kind==TokenKind.keyword && t.id.among(kwfalse, kwtrue, kwnull))
				)
				{ t.level = level; }else
				{ t.raiseError("Unknown token", fileName); }
			}
		}
		
		if(expectStack.length)
		tokens[$-1].raiseError("Expecting closing tokens. (%s)".format(expectStack.length), fileName); 
		enforce(level==0, "Fatal error: JsonHierarchy level!=0"); 
	} 
	
	//collectAndReplaceQuotedStrings() /////////////////////////////////////////
	
	/// Finds and collects "" quoted string literals and replaces them with a given string
	string[] collectAndReplaceQuotedStrings(ref string s, string replacement)
	{
		string[] res; 
		string processed, act = s; 
		while(1)
		{
			immutable quote = '"'; 
			auto idx = act.indexOf(quote); 
			if(idx<0)
			break; 
			
			processed ~= act[0..idx]; 
			act = act[idx..$]; 
			
			//find ending quote
			string qstr = act[0..1]; act = act[1..$]; 
			do
			{
				idx = act.indexOf(quote); 
				if(idx<0)
				throw new Exception("Unterminated string literal."); 
				qstr ~= act[0..idx+1]; 
				act = act[idx+1..$]; 
			}while(qstr.endsWith(`\"`)); 
			
			Token[] tokens; 
			auto error = tokenize("string literal tokenizer", qstr, tokens); 
			if(error!="")
			throw new Exception("Error decoding string literal: "~error); 
			enforce(tokens.length==1 && tokens[0].isString, "Error decoding string literal: String literal expected."); 
			
			res ~= tokens[0].data.to!string; 
			
			processed ~= replacement; //mark the position
		}
		processed ~= act; 
		s = processed; 
		return res; 
	} 
	
	//Big test //////////////////////////////////////////////
	
	void testTokenizer()
	{
		Time tTokenize = 0*second, tFull = 0*second; 
		int size; 
		
		string test(File f)
		{
			Token[] tokens; 
			auto s = f.readText; 
			size += s.length; 
			
			auto t0 = QPS; 
			tokenize(f.fullName, s, tokens); 
			tTokenize += QPS-t0; 
			
			t0 = QPS; 
			auto res = tokenize2(s, f.fullName); 
			tFull += QPS-t0; 
			
			return res.text; 
		} 
		
		print("\n\nTesting tokenizer & syntax highlighter..."); 
		
		auto path = Path(`c:\d\libs\het\test\testTokenizerData`); 
		auto s = path.files(`*.d`).map!(f => test(f)).join; 
		
		File(path, `result.txt`).write(s); 
		print("tokenizer time:", tTokenize.value(second), "size:", size, "MB/s:", size/1024.0/1024.0/tTokenize.value(second)); 
		print("full time:", tFull.value(second)    , "size:", size, "MB/s:", size/1024.0/1024.0/tFull.value(second)    ); 
		enforce(File(path, `reference.txt`).readText == s, "Tokenizer correctness test failed."); 
		print("\33\12Tokenizer works correctly\33\7"); 
		
		/*
			 Known results:
					200415:
						tokenizer time: 0.0538597 size: 1104899 MB/s: 19.564
						full time: 0.126472 size: 1104899 MB/s: 8.3316
					200415: unicode support: std.uni works well
						tokenizer time: 0.0707722 size: 1447158 MB/s: 19.5008
						full time: 0.165943 size: 1447158 MB/s: 8.31683
		*/
		
	} 
	
	
}

version(/+$DIDE_REGION Syntax Presets+/all)
{
	private enum TBL_DefaultSyntaxPreset = 
	(表([
		[q{Whitespace},q{(RGB(0xc7c5c5))},q{(RGB(0x2f2f2f))},q{""}],
		[q{Selected},q{(RGB(clBlack))},q{(RGB(clPink))},q{""}],
		[q{FoundAct},q{(RGB(clBlack))},q{(RGB(clPink))},q{""}],
		[q{FoundAlso},q{(RGB(clBlack))},q{(RGB(0x9890BF))},q{""}],
		[q{NavLink},q{(RGB(0xFF8888))},q{(RGB(0x2d2d2d))},q{"u"}],
		[q{Number},q{(RGB(0x0094FA))},q{(RGB(0x2d2d2d))},q{""}],
		[q{String},q{(RGB(0x64E000))},q{(RGB(0x283f28))},q{""}],
		[q{Keyword},q{(RGB(0x5C00F6))},q{(RGB(0x2d2d2d))},q{"b"}],
		[q{Symbol},q{(RGB(0x00E2E1))},q{(RGB(0x2d2d2d))},q{""}],
		[q{Comment},q{(RGB(0xf75Dd5))},q{(RGB(0x442d44))},q{"i"}],
		[q{Directive},q{(RGB(0x4Db5e6))},q{(RGB(0x2d4444))},q{""}],
		[q{Identifier1},q{(RGB(0xc7c5c5))},q{(RGB(0x2d2d2d))},q{""}],
		[q{Identifier2},q{(RGB(clGreen))},q{(RGB(0x2d2d2d))},q{""}],
		[q{Identifier3},q{(RGB(clTeal))},q{(RGB(0x2d2d2d))},q{""}],
		[q{Identifier4},q{(RGB(0x9136AA))},q{(RGB(0x2d2d2d))},q{""}],
		[q{Identifier5},q{(RGB(0x0060f0))},q{(RGB(0x2d2d2d))},q{""}],
		[q{Identifier6},q{(RGB(0xf06000))},q{(RGB(0x2d2d2d))},q{""}],
		[q{Label},q{(RGB(0xFFA43B))},q{(RGB(0x2d2d2d))},q{"i"}],
		[q{Attribute},q{(RGB(0xAAB42B))},q{(RGB(0x2d2d2d))},q{"b"}],
		[q{BasicType},q{(RGB(clWhite))},q{(RGB(0x2d2d2d))},q{"b"}],
		[q{Binary1},q{(RGB(0x2d2d2d))},q{(RGB(0x20bCFA))},q{""}],
		[],
		[q{Error},q{(RGB(clWhite))},q{(RGB(clRed))},q{""}],
		[q{Exception},q{(RGB(clYellow))},q{(RGB(clRed))},q{""}],
		[q{Warning},q{(RGB(clBlack))},q{(RGB(clYellow))},q{""}],
		[q{Deprecation},q{(RGB(clBlack))},q{(RGB(clAqua))},q{""}],
		[q{Note},q{(RGB(clBlack))},q{(RGB(clPostit))},q{"i"}],
		[q{Todo},q{(RGB(clWhite))},q{(RGB(clWowBlue))},q{"i"}],
		[q{Opt},q{(RGB(clWhite))},q{(RGB(clWowPurple))},q{"i"}],
		[q{Bug},q{(RGB(clWhite))},q{(RGB(clOrange))},q{"i"}],
		[q{Link},q{(RGB(clWowBlue))},q{(RGB(clWhite))},q{"u"}],
		[q{Code},q{(RGB(0xc7c5c5))},q{(RGB(0x362E36))},q{""}],
		[q{Console},q{(RGB(clWhite))},q{(RGB(clBlack))},q{""}],
		[q{Interact},q{(RGB(clBlack))},q{(RGB(clWhite))},q{""}],
		[q{Inherit},q{(RGB(clBlack))},q{(RGB(clWhite))},q{""}],
	]))
	,
	TBL_LightSyntaxPreset =
	(表([
		[q{Whitespace},q{(RGB(clBlack))},q{(RGB(clWhite))},q{""}],
		[q{Selected},q{(RGB(clWhite))},q{(RGB(10841427))},q{""}],
		[q{FoundAct},q{(RGB(0xFCFDCD))},q{(RGB(clBlack))},q{""}],
		[q{FoundAlso},q{(RGB(clBlack))},q{(RGB(0x78AAFF))},q{""}],
		[q{NavLink},q{(RGB(clBlue))},q{(RGB(clWhite))},q{"u"}],
		[q{Number},q{(RGB(clBlue))},q{(RGB(clWhite))},q{""}],
		[q{String},q{(RGB(clBlue))},q{(RGB(clSkyBlue))},q{""}],
		[q{Keyword},q{(RGB(clNavy))},q{(RGB(clWhite))},q{"b"}],
		[q{Symbol},q{(RGB(clBlack))},q{(RGB(clWhite))},q{""}],
		[q{Comment},q{(RGB(clNavy))},q{(RGB(clYellow))},q{"i"}],
		[q{Directive},q{(RGB(clTeal))},q{(RGB(clWhite))},q{""}],
		[q{Identifier1},q{(RGB(clBlack))},q{(RGB(clWhite))},q{""}],
		[q{Identifier2},q{(RGB(clGreen))},q{(RGB(clWhite))},q{""}],
		[q{Identifier3},q{(RGB(clTeal))},q{(RGB(clWhite))},q{""}],
		[q{Identifier4},q{(RGB(clPurple))},q{(RGB(clWhite))},q{""}],
		[q{Identifier5},q{(RGB(0x0040b0))},q{(RGB(clWhite))},q{""}],
		[q{Identifier6},q{(RGB(0xb04000))},q{(RGB(clWhite))},q{""}],
		[q{Label},q{(RGB(clBlack))},q{(RGB(0xDDFFEE))},q{"u"}],
		[q{Attribute},q{(RGB(clPurple))},q{(RGB(clWhite))},q{"b"}],
		[q{BasicType},q{(RGB(clTeal))},q{(RGB(clWhite))},q{"b"}],
		[q{Binary1},q{(RGB(clWhite))},q{(RGB(clBlue))},q{""}],
	]))
	,
	TBL_ClassicSyntaxPreset =
	(表([
		[q{Whitespace},q{(RGB(clEgaYellow))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{Selected},q{(RGB(clEgaLowBlue))},q{(RGB(clEgaLightGray))},q{""}],
		[q{FoundAct},q{(RGB(clEgaLightGray))},q{(RGB(clEgaBlack))},q{""}],
		[q{FoundAlso},q{(RGB(clEgaLightGray))},q{(RGB(clEgaBrown))},q{""}],
		[q{NavLink},q{(RGB(clEgaHighRed))},q{(RGB(clEgaLowBlue))},q{"u"}],
		[q{Number},q{(RGB(clEgaYellow))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{String},q{(RGB(clEgaHighCyan))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{Keyword},q{(RGB(clEgaWhite))},q{(RGB(clEgaLowBlue))},q{"b"}],
		[q{Symbol},q{(RGB(clEgaYellow))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{Comment},q{(RGB(clEgaLightGray))},q{(RGB(clEgaLowBlue))},q{"i"}],
		[q{Directive},q{(RGB(clEgaHighGreen))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{Identifier1},q{(RGB(clEgaYellow))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{Identifier2},q{(RGB(clEgaHighGreen))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{Identifier3},q{(RGB(clEgaHighCyan))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{Identifier4},q{(RGB(clEgaHighMagenta))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{Identifier5},q{(RGB(clEgaBrown))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{Identifier6},q{(RGB(clEgaHighBlue))},q{(RGB(clEgaLowBlue))},q{""}],
		[q{Label},q{(RGB(clBlack))},q{(RGB(clEgaHighCyan))},q{""}],
		[q{Attribute},q{(RGB(clEgaHighMagenta))},q{(RGB(clEgaLowBlue))},q{"b"}],
		[q{BasicType},q{(RGB(clEgaHighCyan))},q{(RGB(clEgaLowBlue))},q{"b"}],
		[q{Binary1},q{(RGB(clEgaLowBlue))},q{(RGB(clEgaYellow))},q{""}],
	]))
	,
	TBL_C64SyntaxPreset =
	(表([
		[q{Whitespace},q{(RGB(clC64LBlue))},q{(RGB(clC64Blue))},q{""}],
		[q{Selected},q{(RGB(clC64Blue))},q{(RGB(clC64LBlue))},q{""}],
		[q{FoundAct},q{(RGB(clC64LGrey))},q{(RGB(clC64Black))},q{""}],
		[q{FoundAlso},q{(RGB(clC64LGrey))},q{(RGB(clC64DGrey))},q{""}],
		[q{NavLink},q{(RGB(clC64Red))},q{(RGB(clC64Blue))},q{""}],
		[q{Number},q{(RGB(clC64Yellow))},q{(RGB(clC64Blue))},q{""}],
		[q{String},q{(RGB(clC64Cyan))},q{(RGB(clC64Blue))},q{""}],
		[q{Keyword},q{(RGB(clC64White))},q{(RGB(clC64Blue))},q{""}],
		[q{Symbol},q{(RGB(clC64Yellow))},q{(RGB(clC64Blue))},q{""}],
		[q{Comment},q{(RGB(clC64LGrey))},q{(RGB(clC64Blue))},q{""}],
		[q{Directive},q{(RGB(clC64Green))},q{(RGB(clC64Blue))},q{""}],
		[q{Identifier1},q{(RGB(clC64Yellow))},q{(RGB(clC64Blue))},q{""}],
		[q{Identifier2},q{(RGB(clC64LGreen))},q{(RGB(clC64Blue))},q{""}],
		[q{Identifier3},q{(RGB(clC64Cyan))},q{(RGB(clC64Blue))},q{""}],
		[q{Identifier4},q{(RGB(clC64Purple))},q{(RGB(clC64Blue))},q{""}],
		[q{Identifier5},q{(RGB(clC64Orange))},q{(RGB(clC64Blue))},q{""}],
		[q{Identifier6},q{(RGB(clC64LBlue))},q{(RGB(clC64Blue))},q{""}],
		[q{Label},q{(RGB(clBlack))},q{(RGB(clC64Cyan))},q{""}],
		[q{Attribute},q{(RGB(clC64Purple))},q{(RGB(clC64Blue))},q{"b"}],
		[q{BasicType},q{(RGB(clC64Cyan))},q{(RGB(clC64Blue))},q{"b"}],
		[q{Binary1},q{(RGB(clC64Blue))},q{(RGB(clC64Yellow))},q{""}],
	])); 
	
	version(/+$DIDE_REGION+/all) {
		RGB structuredColor(string name, RGB def = clGray)
		{
			switch(name)
			{
				mixin((
					(表([
						[q{"template" },q{(RGB(174,  74,  54))}],
						[q{"enum" },q{(RGB(245, 156,   0))}],
						[q{"alias" },q{(RGB(238, 114,   3))}],
						[q{"if", "switch", "final switch", "else"},q{(RGB(255,  19,  79))}],
						[q{"for", "do", "while", "foreach", "foreach_reverse"},q{(RGB(255,  79,  39))}],
						[q{
							"version", "debug", "static if", "static foreach", 
							"static foreach_reverse", "static assert"
						},q{(RGB(255,  10, 119))}],
						[q{"module", "import"},q{(RGB(178,  28, 145))}],
						[q{"unittest" },q{(RGB(115,  45, 164))}],
						[q{"section",},q{(RGB( 22, 186, 231))}],
						[q{"with" },q{(RGB(  0, 134, 192))}],
						[q{"__attr" },q{(RGB(  0,  79, 159))}],
						[q{"class" },q{(RGB(134, 188,  37))}],
						[q{"interface" },q{(RGB(101, 179,  46))}],
						[q{"struct" },q{(RGB(  0, 120,  88))}],
						[q{"union" },q{(RGB(  0, 169, 132))}],
						[q{"mixin template" },q{(RGB(255, 227, 126))}],
						[q{"mixin" },q{(RGB(255,  62,  47))}],
						[q{"statement" },q{(RGB(128, 128, 128))}],
						[q{"function", "invariant"},q{(RGB(192, 192, 192))}],
						[q{"__region" },q{(RGB(128, 128, 128))}],
						[q{"layout" },q{(RGB( 85, 135, 166))}],
						[q{"try" },q{(RGB(200, 250, 189))}],
						[q{"scope" },q{(RGB( 50, 250, 189))}],
						[q{
							"assert", "break", "continue", "goto", 
							"goto case", "return", "enforce", "throw"
						},q{(RGB(251, 128, 174))}],
						[q{"auto" },q{(RGB(  0, 255, 255))}],
					]))
				).調!(GEN_ReturnCases)); 
				default: 	return def; 
			}
		} 
		
		struct SyntaxStyle
		{
			RGB fontColor, bkColor; ushort fontFlags; //1:b, 2:i, 4:u
			
			this(RGB fontColor, RGB bkColor, uint fontFlags=0)
			{
				this.fontColor = fontColor; 
				this.bkColor = bkColor; 
				this.fontFlags = (cast(ushort)(fontFlags)); 
			} 
			
			this(RGB fontColor, RGB bkColor, string fontFlags="")
			{
				uint f(char ch, uint val) => fontFlags.canFind(ch)?val:0; 
				this(fontColor, bkColor, (cast(ushort)(f('b', 1) | f('i', 2) | f('u', 4)))); 
			} 
		} 
		
		private string GEN_SyntaxPresetFields(表 TBL, char separ)
		=> TBL.rows.map!((r)=>(r[0]~separ~`SyntaxStyle(`~r[1..4].join(',')~`)`)).join(','); 
		
		mixin(iq{
			enum SyntaxKind : ubyte
			{$(TBL_DefaultSyntaxPreset.rows.map!"a[0]".join(','))} 
			struct SyntaxPreset
			{
				align(1): string presetName = "Dark";  
				SyntaxStyle $(GEN_SyntaxPresetFields(TBL_DefaultSyntaxPreset, '=')); 
				ref const(SyntaxStyle) opIndex(SyntaxKind s) => (&Whitespace)[s]; 
			} 
		}.text); 
		
		static foreach(m; EnumMembers!SyntaxKind)
		mixin("alias sk* = SyntaxKind.*;".replace('*', m.text)); 
		
		private string GEN_SyntaxPreset(string name, 表 TBL)
		=> iq{SyntaxPreset($(name.quoted),$(GEN_SyntaxPresetFields(TBL, ':')))}.text; 
		
		static immutable builtinSyntaxPresets = 
		[
			SyntaxPreset(), 
			mixin(GEN_SyntaxPreset("Light", TBL_LightSyntaxPreset)), 
			mixin(GEN_SyntaxPreset("Classic", TBL_ClassicSyntaxPreset)), 
			mixin(GEN_SyntaxPreset("C64", TBL_C64SyntaxPreset))
		]; 
		
		__gshared SyntaxPreset g_syntaxPreset = builtinSyntaxPresets[0]; 
		
		ref const(SyntaxStyle) syntaxStyle(SyntaxKind syntax)
		=> g_syntaxPreset[syntax]; 
		
		RGB syntaxFontColor(SyntaxKind syntax)
		=> syntaxStyle(syntax).fontColor; 
		
		RGB syntaxBkColor  (SyntaxKind syntax)
		=> syntaxStyle(syntax).bkColor; 
		
		RGB clCodeBackground	()
		=> syntaxBkColor(skWhitespace); 
		
		
		
	}
}version(/+$DIDE_REGION Keywords+/all)
{
	
	struct KeywordSearchTree
	{
		/+
			Opt: Do a benchmark with a char version instead of dchar!  
			All this is turned into code, the layout of the struct doesn't matter.
		+/
		/+Link: https://forum.dlang.org/post/xilyefahtonmvdnuioyx@forum.dlang.org+/
		
		dchar ch/+root is always 0xff, it is there to hold subNodes.+/; 
		int code; 
		KeywordSearchTree[] subNodes; 
		
		int search(string s) const
		{
			if(s.empty) return 0; 
			foreach(const sn; subNodes)
			{
				if(sn.ch==s.front)
				{
					s.popFront; 
					if(!s.empty) if(const a = sn.search(s)) return a; 
					return sn.code; 
				}
			}
			return 0; 
		} 
		
		void addSubNode(string s, int scode)
		{
			if(s.empty) return; 
			
			auto idx = subNodes.map!"a.ch".countUntil(s.front); 
			if(idx<0) { idx = subNodes.length; subNodes ~= KeywordSearchTree(s.front); }
			
			s.popFront; 
			if(s.empty)	subNodes[idx].code = scode; 
			else	subNodes[idx].addSubNode(s, scode); 
		} 
		
		static KeywordSearchTree build(string[] keywords)
		{
			KeywordSearchTree root; 
			foreach(i, act; keywords)
			root.addSubNode(act, (cast(int)(i+1))); 
			return root; 
		} 
	} 
	
	int startsWithKeyword(KeywordSearchTree tree, R)(R s)
	{
		//pragma(msg, __PRETTY_FUNCTION__); 
		
		if(s.empty) return 0; 
		switch(s.front)
		{
			static foreach(sn; tree.subNodes)
			{
				case sn.ch: {
					s.popFront; 
					
					if(!s.empty) if(const res = startsWithKeyword!sn(s)) return res; 
					
					if(
						s.empty || !s.front.isDLangIdentifierCont || !sn.ch.isDLangIdentifierCont
						/+whole words only, except the keyword is not ends with wordChar+/
					)
					return sn.code; 
					
					return 0; 
				}
			}
			default: return 0; 
		}
	} 
	
	int startsWithKeyword(string[] keywords, R)(R s)
	{
		enum tree = KeywordSearchTree.build(keywords); 
		return startsWithKeyword!tree(s); 
	} 
	
	
	////////////////////////////////////////////////////////////////////////////////
	///  Basic Types                                                             ///
	////////////////////////////////////////////////////////////////////////////////
	
	//Todo: some types are no more. Complex numbers for example.
		 //|---> maps exactly to kwEnums
	enum BasicType:byte	
	{ Unknown,	Byte, UByte, Short, UShort, Int, UInt, Long,	ULong, Cent, UCent, Float, Double, Real, IFloat, IDouble, IReal, CFloat, CDouble, CReal, Bool, Char, WChar, DChar, Void	} 
	auto BasicTypeBytes	 =[0,	   1,	    1,     2,      2,	4,    4,    8,     8,   16,    16,     4,      8,	  10,      4,       8,	   10,      8,      16,    20,	   1,	   1,	2,     4,	   0]; 
	auto BasicTypeBits	 =[0,	   8,	    8,    16,     16,  32,   32,   64,    64,  128,   128,    32,     64,	  80,     32,      64,	   80,     64,     128,   160,	   8,	   8,    16,    32,	   0]; 
	
	bool isInteger	 (BasicType b)
	{ return b>=BasicType.Byte   && b<=BasicType.UCent; } 
	bool isSigned	 (BasicType b)
	{ return b&1; } 
	bool isFloat	 (BasicType b)
	{ return b>=BasicType.Float	&& b<=BasicType.CReal; } 
	bool isImag	 (BasicType b)
	{ return b>=BasicType.IFloat	&& b<=BasicType.IReal; } 
	bool isComplex	 (BasicType b)
	{ return b>=BasicType.CFloat	&& b<=BasicType.CReal; } 
	bool isBool	 (BasicType b)
	{ return b==BasicType.Bool; } 
	bool isChar	 (BasicType b)
	{ return b>=BasicType.Char   && b<=BasicType.DChar; } 
	bool isVoid	 (BasicType b)
	{ return b==BasicType.Void; } 
	
	////////////////////////////////////////////////////////////////////////////////
	///  Keywords                                                                ///
	////////////////////////////////////////////////////////////////////////////////
	
	private enum _keywordStrs = [
		 //last items of categories must be untouched!!!
		//attributes
			//TypeCTors
				"const","immutable","inout","shared",
			//StorageClasses
				"extern","align","deprecated","static","abstract","final","override","synchronized","auto","scope","nothrow","pure","__gshared","ref","lazy","out",
			//ProtectionAttributes
				"private","protected","public","export","package",
		
		//values
			"null","false","true","this","super",
		
		//basic types
			//ints
				"byte","ubyte",             "short","ushort",               "int","uint",       "long","ulong",         //these are deprecated: "cent","ucent",
			//floats
				"float","double","real",    //these are deprecated: "ifloat","idouble","ireal",     "cfloat","cdouble","creal",
			//others
				"bool",                         "char","wchar","dchar",
			/+popular aliases: +/
				"string", "wstring", "dstring",
				"size_t", "sizediff_t", "ptrdiff_t", "noreturn",
		
				"File", "Path", "DateTime", "Date", "Time",
		
				"Object",
		
				"Vector",
				"vec2", "dvec2", "ivec2", "uvec2", "bvec2", "RG",
				"vec3", "dvec3", "ivec3", "uvec3", "bvec3", "RGB",
				"vec4", "dvec4", "ivec4", "uvec4", "bvec4", "RGBA",
		
				"Matrix",
				"mat2", "mat3", "mat4", "mat2x3", "mat2x4", "mat3x2", "mat3x4", "mat4x2", "mat4x3",
				"dmat2", "dmat3", "dmat4", "dmat2x3", "dmat2x4", "dmat3x2", "dmat3x4", "dmat4x2", "dmat4x3",
		
				"Bounds",
				"bounds1", "dbounds1", "ibounds1",
				"bounds2", "dbounds2", "ibounds2",
				"bounds3", "dbounds3", "ibounds3",
		
			//the last basic type is void:
				"void",
		
		//user definied types
			"alias","enum","interface","struct","class","union","delegate","function",
		
		//program keywords
			"asm"/*,"body" deprecated */,"break","case","catch","continue","default","do","else","finally","for","foreach","foreach_reverse","goto",
			"if","invariant","module","return","switch","template","throw","try","unittest","while","with",
			"assert","debug","import","mixin","version",
		
		//special functions
			"cast","pragma","typeid","typeof","__traits","__parameters","__vector","__rvalue",
		
		//special keywords
			"__EOF__","__DATE__","__TIME__","__TIMESTAMP__","__DATETIME__"/+//EXTRA+/,"__VENDOR__","__VERSION__",
			"__FILE__","__FILE_FULL_PATH__","__MODULE__","__LINE__","__FUNCTION__","__PRETTY_FUNCTION__",
		
		//operators
			"in","is","new", /*"delete",*/
	]; 
	
	//enum declaration
	mixin("enum {kwUnknown, kw"~_keywordStrs.join(",kw")~"}"); 
	
	enum KeywordCat
	{ Unknown, Attribute, Value, BasicType, UserDefiniedType, Keyword, SpecialFunct, SpecialKeyword, Operator} 
	
	KeywordCat kwCatOf(int k)
	{
		with(KeywordCat)
		{
			if(k<=kwUnknown		)
			return Unknown	; 
			if(k<=kwpackage		)
			return Attribute	; 
			if(k<=kwsuper	)
			return Value	; 
			if(k<=kwvoid	)
			return BasicType	; 
			if(k<=kwfunction	)
			return UserDefiniedType	; 
			if(k<=kwversion	)
			return Keyword	; 
			if(k<=kw__vector	)
			return SpecialFunct	; 
			if(k<=kw__PRETTY_FUNCTION__	)
			return SpecialKeyword	; 
			if(k<=kwnew	)
			return Operator	; 
			return Unknown; 
		}
	} 
	
	bool kwIsValid	  (int k)
	{ return kwCatOf(k)!=KeywordCat.Unknown	; } 
	bool kwIsAttribute	  (int k)
	{ return kwCatOf(k)==KeywordCat.Attribute	; } 
	bool kwIsValue	  (int k)
	{ return kwCatOf(k)==KeywordCat.Value	; } 
	bool kwIsBasicType	  (int k)
	{ return kwCatOf(k)==KeywordCat.BasicType	; } 
	bool kwIsUserDefiniedType	  (int k)
	{ return kwCatOf(k)==KeywordCat.UserDefiniedType	; } 
	bool kwIsKeyword	  (int	k)
	{ return kwCatOf(k)==KeywordCat.Keyword	; } 
	bool kwIsSpecialFunct		(int k)
	{ return kwCatOf(k)==KeywordCat.SpecialFunct	; } 
	bool kwIsSpecialKeyword	  (int k)
	{ return kwCatOf(k)==KeywordCat.SpecialKeyword	; } 
	bool kwIsOperator	  (int k)
	{ return kwCatOf(k)==KeywordCat.Operator	; } 
	
	int kwLookup(string s)
	{
		auto p = tdKeywords.lookup(s); 
		return p ? *p+1 : kwUnknown; 
	} 
	
	KeywordCat kwCatOf(string s)
	{ return kwCatOf(kwLookup(s)); } 
	
	string kwStr(int kw)
	{ return tdKeywords.keyOf(kw); } 
	
	bool isImportantDlangKeyword(string s)
	=> !!s.kwLookup; 
	
	
	////////////////////////////////////////////////////////////////////////////////
	///  Operators                                                               ///
	////////////////////////////////////////////////////////////////////////////////
	
	//whitespace: 20,09,0A,0D
	//01234567890123456789012345678901
	//numbers:	0123456789aAbBcCdDeEfFgGhHiIjJkK
	//letters:	lLmMnNoOpPqQrRsStTuUvVwWxXyYzZ_
	//symbols:	@!"#$%&'()*+-./[\]^_{|}~` :;<=>?
	
	//@
	//! !=
	//# unused
	//$ unused
	//% %=
	//& &= &&
	//* *=
	
	//+ += ++
	//- -= --
	//. .. ...
	/// /=
	//\ unused
	//^ ^= ^^ ^^=
	//| |= ||
	//~ ~=
	//:
	//;
	//< << <<= <=
	//= ==
	//> >> >>> >= >>= >>>=
	//?
	//in is new delete
	
	private enum _operatorStrs = [
		 //Todo: make it a Map, after it has a working static initializer.
			"."	, "dot"	, ".."	, "dotDot"	,	"..."	, "dotDotDot"	,
			"?"	, "question"	, ","	, "comma"	, ";"	, "semiColon"	,
			":"	, "colon"	, "$"	, "dollar"	, "@"	, "atSign"	,
			"="	, "assign"	, "=>"	, "lambda"	, "#"	, "hashMark"	,
			"\\"	, "backSlash"	,				//backslash only allower for for quoted texts
									
			"("	, "roundBracketOpen"	, ")"	, "roundBracketClose"	,		
			"["	, "squareBracketOpen"	, "]"	, "squareBracketClose"	,		
			"{"	, "curlyBracketOpen"	, "}"	, "curlyBracketClose"	,		
			"q{"	, "tokenString"	,				
									
			"!"	, "not"	,				
			"&"	, "and"	, "&="	, "AndAssign"	, "&&"	, "andAnd"	,
			"|"	, "or"	, "|="	, "OrAssign"	, "||"	, "orOr"	,
			"^"	, "xor"	, "^="	, "XorAssign"	,		
			"~"	, "complement"	, "~="	, "ComplementAssign"	,		
									
			"-"	, "sub"	, "-="	, "SubAssign"	, "--"	, "subSub"	,
			"+"	, "add"	, "+="	, "AddAssign"	, "++"	, "addAdd"	,
			"*"	, "mul"	, "*="	, "MulAssign"	,
			"/"	, "div"	, "/="	, "DivAssign"	,
			"%"	, "mod"	, "%="	, "ModAssign"	,
			"^^"	, "power"	, "^^="	, "PowerAssign"	,
							
			"<<"	 ,"shl"	 , "<<="	 ,"ShlAssign"	,
			">>"	 ,"sar"	 , ">>="	 ,"SarAssign"	,
			">>>"	 ,"shr"	 , ">>>="	 ,"ShrAssign"	,
							
			"<"	 ,"less"	 , "<="	 ,"LessEqual"	,
			">"	 ,"greater"	 , ">="	 ,"GreaterEqual"	,
			"=="	 ,"equal"	 ,
			"!="	 ,"notEqual"	 ,
		
		/*
			  "<>"       ,"lessGreater",         "<>="      ,"LessGreaterEqual",
				"!<"					 ,"notLess",	     "!<="	    ,"notLessEqual",
				"!>"					 ,"notGreater",	     "!>="	    ,"notGreaterEqual",
				"!<>"	     ,"notLessGreater",	     "!<>="	    ,"notLessGreaterEqual", these unordered compares are deprecated
		*/
		
			"in"	 ,"in"	, "is"	, "is"	, "new"	, "new"	, "delete"	, "delete"
	]; 
	
	string[] _operatorEnums()
	{
			string[] r; 
			foreach(idx, s; _operatorStrs)
		if(idx&1)
		r ~= "op"~s; 
		return r; 
	} string[] _operatorMaps()
	{
			string[] r; 
			foreach(idx, s; _operatorStrs)
		if(idx&1)
		r ~= '`'~_operatorStrs[idx-1]~"`:op"~s; 
		return r; 
	} 
	
	//enum declaration
	mixin("enum {opUnknown, "~_operatorEnums.join(',')~'}'); 
	
	int opParse(string s, ref int len)
	{
		auto p = tdOperators.parse(s, len); 
		return p ? *p : opUnknown; 
	} int opParse(string s)
	{
		int len; 
		return opParse(s, len); 
	} 
	
	string opStr(int op)
	{ return tdOperators.keyOf(op); } 
	
	////////////////////////////////////////////////////////////////////////////////
	///  Named Character Entries                                                 ///
	////////////////////////////////////////////////////////////////////////////////
	
	dchar nceLookup(string s)
	{
		auto p = tdNamedCharEntries.lookup(s); 
		return p ? *cast(dchar*)(p) : replacementDchar; 
	} 
	
	
	////////////////////////////////////////////////////////////////////////////////
	///  Token Dictionaries                                                      ///
	////////////////////////////////////////////////////////////////////////////////
	
	private: __gshared: 
	struct TokenDictionary(T)
	{
		T[string] arr; 
		int maxLen; 
		
		void postInit()
		{
			arr.rehash; 
			maxLen = 0; 
			foreach(s; arr.keys)
			maximize(maxLen, cast(int)s.length); 
		} 
		
		T* parse(string s, ref int resLen)
		{
			foreach_reverse(len; 1..min(maxLen, s.length)+1)
			{
				if(auto p = s[0..len] in arr)
				{
					resLen = len; 
					return p; 
				}
			}
			return null; 
		} 
		
		T* lookup(string s)
		{ return s in arr; } 
		
		string keyOf(const T value)
		{
			foreach(const kv; arr.byKeyValue)
			if(kv.value==value)
			return kv.key; 
			return ""; 
		} 
	} 
	
	__gshared TokenDictionary!(int) tdKeywords, tdOperators, tdNamedCharEntries; 
	
	public void initializeKeywordDictionaries()
	{
		//initKeywords;
		foreach(idx, s; _keywordStrs)
		tdKeywords.arr[s] = idx.to!int; 
		tdKeywords.postInit; 
		
		//init operators
		tdOperators.arr = mixin("["~_operatorMaps.join(',')~"]"); 
		tdOperators.postInit; 
		
		//init named char entries
		tdNamedCharEntries.arr = 
		[
			"quot":34,"amp":38,"lt":60,"gt":62,"OElig":338,"oelig":339,"Scaron":352,"scaron":353,"Yuml":376,"circ":710,"tilde":732,"ensp":8194,"emsp":8195,"thinsp":8201,
			"zwnj":8204,"zwj":8205,"lrm":8206,"rlm":8207,"ndash":8211,"mdash":8212,"lsquo":8216,"rsquo":8217,"sbquo":8218,"ldquo":8220,"rdquo":8221,"bdquo":8222,
			"dagger":8224,"Dagger":8225,"permil":8240,"lsaquo":8249,"rsaquo":8250,"euro":8364,"nbsp":160,"iexcl":161,"cent":162,"pound":163,"curren":164,"yen":165,
			"brvbar":166,"sect":167,"uml":168,"copy":169,"ordf":170,"laquo":171,"not":172,"shy":173,"reg":174,"macr":175,"deg":176,"plusmn":177,"sup2":178,"sup3":179,
			"acute":180,"micro":181,"para":182,"middot":183,"cedil":184,"sup1":185,"ordm":186,"raquo":187,"frac14":188,"frac12":189,"frac34":190,"iquest":191,
			"Agrave":192,"Aacute":193,"Acirc":194,"Atilde":195,"Auml":196,"Aring":197,"AElig":198,"Ccedil":199,"Egrave":200,"Eacute":201,"Ecirc":202,"Euml":203,
			"Igrave":204,"Iacute":205,"Icirc":206,"Iuml":207,"ETH":208,"Ntilde":209,"Ograve":210,"Oacute":211,"Ocirc":212,"Otilde":213,"Ouml":214,"times":215,
			"Oslash":216,"Ugrave":217,"Uacute":218,"Ucirc":219,"Uuml":220,"Yacute":221,"THORN":222,"szlig":223,"agrave":224,"aacute":225,"acirc":226,"atilde":227,
			"auml":228,"aring":229,"aelig":230,"ccedil":231,"egrave":232,"eacute":233,"ecirc":234,"euml":235,"igrave":236,"iacute":237,"icirc":238,"iuml":239,"eth":240,
			"ntilde":241,"ograve":242,"oacute":243,"ocirc":244,"otilde":245,"ouml":246,"divide":247,"oslash":248,"ugrave":249,"uacute":250,"ucirc":251,"uuml":252,
			"yacute":253,"thorn":254,"yuml":255,"fnof":402,"Alpha":913,"Beta":914,"Gamma":915,"Delta":916,"Epsilon":917,"Zeta":918,"Eta":919,"Theta":920,"Iota":921,
			"Kappa":922,"Lambda":923,"Mu":924,"Nu":925,"Xi":926,"Omicron":927,"Pi":928,"Rho":929,"Sigma":931,"Tau":932,"Upsilon":933,"Phi":934,"Chi":935,"Psi":936,
			"Omega":937,"alpha":945,"beta":946,"gamma":947,"delta":948,"epsilon":949,"zeta":950,"eta":951,"theta":952,"iota":953,"kappa":954,"lambda":955,"mu":956,
			"nu":957,"xi":958,"omicron":959,"pi":960,"rho":961,"sigmaf":962,"sigma":963,"tau":964,"upsilon":965,"phi":966,"chi":967,"psi":968,"omega":969,"thetasym":977,
			"upsih":978,"piv":982,"bull":8226,"hellip":8230,"prime":8242,"Prime":8243,"oline":8254,"frasl":8260,"weierp":8472,"image":8465,"real":8476,"trade":8482,
			"alefsym":8501,"larr":8592,"uarr":8593,"rarr":8594,"darr":8595,"harr":8596,"crarr":8629,"lArr":8656,"uArr":8657,"rArr":8658,"dArr":8659,"hArr":8660,
			"forall":8704,"part":8706,"exist":8707,"empty":8709,"nabla":8711,"isin":8712,"notin":8713,"ni":8715,"prod":8719,"sum":8721,"minus":8722,"lowast":8727,
			"radic":8730,"prop":8733,"infin":8734,"ang":8736,"and":8743,"or":8744,"cap":8745,"cup":8746,"int":8747,"there4":8756,"sim":8764,"cong":8773,"asymp":8776,
			"ne":8800,"equiv":8801,"le":8804,"ge":8805,"sub":8834,"sup":8835,"nsub":8836,"sube":8838,"supe":8839,"oplus":8853,"otimes":8855,"perp":8869,"sdot":8901,
			"lceil":8968,"rceil":8969,"lfloor":8970,"rfloor":8971,"loz":9674,"spades":9824,"clubs":9827,"hearts":9829,"diams":9830,"lang":10216,"rang":10217
		]; 
		tdNamedCharEntries.postInit; 
	} 
	
	
	
	
	////////////////////////////////////////////////////////////////////////////////
	///  GCN instruction detector                                                ///
	////////////////////////////////////////////////////////////////////////////////
	
	public: 
	//Todo: These are deprecated. Make use the latest isGCNWord()
	
	bool isGCNInstruction(string s)
	{ return GCNInstructionKind(s)!=0; } 
	
	//returns nonzero if found something. 1=vector, 2=scalar 3=misc
	ubyte GCNInstructionKind(string s)
	{
											 //0	1	2	3	4	5	6
		static GCNPrefix1 = ["buffer_",	"ds_",	"flat_",	"image_",	"s_",	"tbuffer_",	"v_"]; 
		
		ubyte type; 
		bool found; 
		
		foreach(i, p; GCNPrefix1)
		if(s.startsWith(p))
		{
			found = true; 
			type = i==6 ? 1 : i==4 ? 2 : 3; //vector, scalar, misc
			break; 
		}
		
		if(!found)
		return 0; 
		
		static GCNPrefix2 = [
			"buffer_atomic", "buffer_load", "buffer_store", "buffer_wbinvl1", "ds_add", "ds_and", "ds_append", "ds_bpermute", "ds_cmpst",
			"ds_condxchg32", "ds_consume", "ds_dec", "ds_gws", "ds_inc", "ds_max", "ds_min", "ds_mskor", "ds_nop", "ds_or", "ds_ordered", "ds_permute", "ds_read",
			"ds_read2", "ds_read2st64", "ds_rsub", "ds_sub", "ds_swizzle", "ds_wrap", "ds_write", "ds_write2", "ds_write2st64", "ds_wrxchg", "ds_wrxchg2",
			"ds_wrxchg2st64", "ds_xor", "flat_atomic", "flat_load", "flat_store", "image_atomic", "image_gather4", "image_get", "image_load", "image_sample",
			"image_store", "s_abs", "s_absdiff", "s_add", "s_addc", "s_addk", "s_and", "s_andn2", "s_ashr", "s_atc", "s_barrier", "s_bcnt0", "s_bcnt1", "s_bfe", "s_bfm",
			"s_bitcmp0", "s_bitcmp1", "s_bitset0", "s_bitset1", "s_branch", "s_brev", "s_buffer", "s_cbranch", "s_cmov", "s_cmovk", "s_cmp", "s_cmpk", "s_cselect",
			"s_dcache", "s_decperflevel", "s_endpgm", "s_ff0", "s_ff1", "s_flbit", "s_getpc", "s_getreg", "s_icache", "s_incperflevel", "s_load", "s_lshl", "s_lshr",
			"s_max", "s_memrealtime", "s_memtime", "s_min", "s_mov", "s_movk", "s_movreld", "s_movrels", "s_mul", "s_mulk", "s_nand", "s_nop", "s_nor", "s_not", "s_or",
			"s_orn2", "s_quadmask", "s_rfe", "s_sendmsg", "s_sendmsghalt", "s_set", "s_sethalt", "s_setkill", "s_setpc", "s_setprio", "s_setreg", "s_setvskip", "s_sext",
			"s_sleep", "s_store", "s_sub", "s_subb", "s_swappc", "s_trap", "s_ttracedata", "s_waitcnt", "s_wakeup", "s_wqm", "s_xnor", "s_xor", "tbuffer_load",
			"tbuffer_store", "v_add", "v_addc", "v_alignbit", "v_alignbyte", "v_and", "v_ashr", "v_ashrrev", "v_bcnt", "v_bfe", "v_bfi", "v_bfm", "v_bfrev", "v_ceil",
			"v_clrexcp", "v_cmp", "v_cmps", "v_cmpsx", "v_cmpx", "v_cndmask", "v_cos", "v_cubeid", "v_cubema", "v_cubesc", "v_cubetc", "v_cvt", "v_div", "v_exp", "v_ffbh",
			"v_ffbl", "v_floor", "v_fma", "v_fract", "v_frexp", "v_interp", "v_ldexp", "v_lerp", "v_log", "v_lshl", "v_lshlrev", "v_lshr", "v_lshrrev", "v_mac", "v_mad",
			"v_madak", "v_madmk", "v_max", "v_max3", "v_mbcnt", "v_med3", "v_min", "v_min3", "v_mov", "v_movreld", "v_movrels", "v_movrelsd", "v_mqsad", "v_msad", "v_mul",
			"v_mullit", "v_nop", "v_not", "v_or", "v_perm", "v_qsad", "v_rcp", "v_readfirstlane", "v_readlane", "v_rndne", "v_rsq", "v_sad", "v_sin", "v_sqrt", "v_sub",
			"v_subb", "v_subbrev", "v_subrev", "v_trig", "v_trunc", "v_writelane", "v_xor"
		]; 
		
		found = false; 
		foreach(p; GCNPrefix2)
		if(s.startsWith(p))
		{ found = true; break; }
		if(!found)
		return 0; 
		
		static GCNSuffix = [
			"add", "all", "and", "append", "b", "b128", "b16", "b32", "b64", "b8", "b96", "barrier", "br", "branch", "buffer", "byte", "c", "cd",
					"cdbgsys", "cdbguser", "cl", "clrexcp", "cmpswap", "consume", "count", "d", "dec", "decperflevel", "dword", "dwordx16", "dwordx2", "dwordx3", "dwordx4",
					"dwordx8", "endpgm", "execnz", "execz", "f16", "f32", "f64", "fcmpswap", "fmax", "fmin", "fork", "gather4", "i16", "i24", "i32", "i4", "i64", "i8", "idx",
					"inc", "incperflevel", "init", "inv", "join", "l", "load", "lod", "lz", "memrealtime", "memtime", "mip", "mode", "nop", "o", "off", "on", "or", "p", "pck",
					"probe", "resinfo", "rsub", "sample", "saved", "sbyte", "sc", "scc0", "scc1", "sendmsg", "sendmsghalt", "sethalt", "setkill", "setprio", "setvskip", "sgn",
					"short", "sleep", "smax", "smin", "sshort", "store", "sub", "swap", "trap", "ttracedata", "u16", "u24", "u32", "u64", "u8", "ubyte", "ubyte0", "ubyte1",
					"ubyte2", "ubyte3", "umax", "umin", "user", "ushort", "v", "vccnz", "vccz", "vol", "waitcnt", "wakeup", "wb", "wbinvl1", "x", "x2", "xor", "xy", "xyz", "xyzw"
		]; 
		
		found = false; 
		foreach(p; GCNSuffix)
		if(s.endsWith("_"~p))
		{ found = true; break; }
		if(!found)
		return 0; 
		
		return type; 
	} 
	
	
	////////////////////////////////////////////////////////////////////////////////
	///  GLSL instruction detector                                               ///
	////////////////////////////////////////////////////////////////////////////////
	
	//Todo: These are deprecated too. Use LangWords!
	
	bool isGLSLInstruction(string s)
	{
		return ["gl_Position", "gl_FragColor"].canFind(s); //Todo: atirni among()-ra
	} 
	
	ubyte GLSLInstructionKind(string s)
	{
		 //0:do nothing, 1:keyword, 2:typeQual, 3:types, 4:values, 5:functs, 6:vars
		static GLSLKeywords = ["break","case","continue","default","do","else","for","if","discard","return","struct","switch","while"]; 
		static GLSLTypeQualifiers = ["attribute","const","inout","invariant","in","out","varying","uniform","flat","noperspective","smooth","centroid","layout","patch","subroutine", "half"]; 
		static GLSLTypes = [
			"bool","void","double","float","int","uint","bvec2","bvec3","bvec4","mat2","mat2x2","mat2x3","mat2x4","mat3","mat3x2","mat3x3","mat3x4","mat4","mat4x2",
					"mat4x3","mat4x4","dmat2","dmat2x2","dmat2x3","dmat2x4","dmat3","dmat3x2","dmat3x3","dmat3x4","dmat4","dmat4x2","dmat4x3","dmat4x4","dvec2","dvec3","dvec4","uvec2","uvec3",
					"uvec4","vec2","vec3","vec4","ivec2","ivec3","ivec4","sampler1D","sampler1DArray","sampler1DArrayShadow","sampler1DShadow","sampler2D","sampler2DArray","sampler2DArrayShadow",
					"sampler2DMS","sampler2DMSArray","sampler2DRect","sampler2DRectShadow","sampler2DShadow","sampler3D","samplerBuffer","samplerCube","samplerCubeArray","samplerCubeArrayShadow",
					"samplerCubeShadow","usampler1D","usampler1DArray","usampler2D","usampler2DArray","usampler2DMS","usampler2DMSarray","usampler2DRect","usampler3D","usamplerBuffer","usamplerCube","usamplerCubeArray"
		]; 
		static GLSLValues = ["true","false"]; 
		static GLSLFuncts = ["sample","isampler1D","isampler1DArray","isampler2D","isampler2DArray","isampler2DMS","isampler2DMSArray","isampler2DRect","isampler3D","isamplerBuffer","isamplerCube","isamplerCubeArray"]; 
		static GLSLVars = [
			"gl_VertexID","gl_InstanceID","gl_Position","gl_PointSize","gl_ClipDistance","gl_PatchVerticesIn","gl_PrimitiveID","gl_InvocationID","gl_in","gl_TessLevelOuter",
					"gl_TessLevelInner","gl_out","gl_TessCoord","gl_PrimitiveIDIn","gl_FragColor","gl_FragCoord","gl_FragDepth","gl_FrontFacing","gl_PointCoord","gl_SamplePosition","gl_SampleMaskIn","gl_Layer","gl_ViewportIndex","gl_SampleMask"
		]; 
		
		//Todo: make it faster with a map
		
		if(GLSLKeywords.canFind(s))
		return 1; 
		if(GLSLTypeQualifiers.canFind(s))
		return 2; 
		if(GLSLTypes.canFind(s))
		return 3; 
		if(GLSLValues.canFind(s))
		return 4; 
		if(GLSLFuncts.canFind(s))
		return 5; 
		if(GLSLVars.canFind(s))
		return 6; 
		return 0; 
	} 
	version(/+$DIDE_REGION SQL syntax+/all)
	{
		/+Link: https://firebirdsql.org/file/documentation/chunk/en/refdocs/fblangref25/fblangref25-appx03-reskeywords.html+/
		/+Link: https://firebirdsql.org/file/documentation/chunk/en/refdocs/fblangref25/fblangref25-reskeywords-allkeywords.html+/
		
		static immutable FB25_CORE_KEYWORDS = 
		[
			/+DDL+/ "CREATE", "TABLE", "ALTER", "ADD", "DROP", "RECREATE", "INDEX", "VIEW", "TRIGGER", "PROCEDURE",
			/+DML+/ "INSERT", "UPDATE", "DELETE", "MERGE", "INTO", "VALUES",
			/+DQL+/ "SELECT", "FROM", "WHERE", "ORDER", "GROUP", "BY", "HAVING", "DISTINCT", "UNION", "ROWS", 
			/+TCL+/ "COMMIT", "ROLLBACK", "SAVEPOINT",
			/+DCL+/ "GRANT", "REVOKE",
			/+Conn+/ "CONNECT", "DISCONNECT",
			/+Keys+/ "PRIMARY", "RDB$DB_KEY", "UNIQUE", "KEY", "CONSTRAINT",
			/+Proc+/ "DECLARE", "BEGIN", "END", "FOR", "WHILE", "EXECUTE", "FETCH", "OPEN", "CLOSE", "RETURNS",
			/+Expr+/ "WITH", "AS", "CASE", "WHEN", "IF", "THEN", "ELSE", 
			/+Joins+/ "JOIN", "INNER", "OUTER", "LEFT", "RIGHT", "FULL", "CROSS", "NATURAL", "ON",
		]; 
		
		string[] FB25_SECURITY_WORDS = 
			["DATABASE", "ADMIN", "USER", "ROLE", "PASSWORD", "PRIVILEGES"]; 
		
		static immutable FB25_TYPES = 
		[
			"BIGINT", "BLOB", "CHAR", "CHARACTER", "DATE", "DEC", "DECIMAL", "DOUBLE", "FLOAT", 
			"INT", "INTEGER", "NCHAR", "NUMERIC", "PRECISION", "REAL", "SMALLINT", "TIME", "TIMESTAMP", 
			"VARYING", "VARCHAR", "LONG", "NULL"
		]; 
		
		static immutable FB25_VARIABLES = 
		[
			"CURRENT_CONNECTION","CURRENT_DATE","CURRENT_ROLE",
			"CURRENT_TIME","CURRENT_TIMESTAMP","CURRENT_TRANSACTION","CURRENT_USER"
		]; 
		
		static immutable FB25_OPERATORS = 
		["AND", "OR", "NOT", "IN", "BETWEEN", "LIKE", "SIMILAR", "IS", "ANY", "ALL", "SOME", "TO"]; 
		
		static immutable FB25_FUNCTIONS = 
		[
			"LOWER", "UPPER", "CAST", "POSITION", "TRIM", "COALESCE",
			"EXTRACT", "YEAR", "YEARDAY", "MONTH", "DAY", "WEEK", "WEEKDAY", "HOUR", "MINUTE", "SECOND", "MILLISECOND",
			"ABS", "ACOS", "ASC", "ASCII_CHAR", "ASCII_VAL", "ASIN", "ATAN", "ATAN2", "BIN_AND", "BIN_NOT", "BIN_OR", 
			"BIN_SHL", "BIN_SHR", "BIN_XOR", "CEIL", "CEILING", "CHAR_TO_UUID", "CONTAINING", "COS", "COSH", 
			"COT", "CSTRING", "DATEDIFF", 
			"EXP", "FLOOR", "LN", "LOG", "LOG10", "MOD", "PAD", "PI", "POWER", "RAND", "ROUND", "SIGN", "SIN", "SINH", 
			"SQRT", "SUBSTRING", "TAN", "TANH", "TRUNC", "UUID_TO_CHAR", 
		]; 
		
		static immutable FB25_AGGRFUNCTIONS = 
		["COUNT", "SUM", "AVG", "MIN", "MAX", ]; 
		
		static immutable FB25_RESERVED_WORDS = 
		
		[
			"AT",
			"BIT_LENGTH","BOTH","CHAR_LENGTH",
			"CHARACTER_LENGTH","CHECK","COLLATE","COLUMN",
			"CURRENT","CURSOR",
			"DEFAULT","DELETING",
			"ESCAPE","EXISTS","EXTERNAL",
			"FILTER","FOREIGN","FUNCTION","GDSCODE","GLOBAL",
			"INSENSITIVE","INSERTING",
			"LEADING",
			"MAXIMUM_SEGMENT","NATIONAL","NO",
			"OCTET_LENGTH","OF","ONLY",
			"PARAMETER","PLAN","POST_EVENT",
			"RECORD_VERSION","RECURSIVE","REFERENCES","RELEASE","RETURNING_VALUES",
			"ROW_COUNT",
			"SENSITIVE","SET","SQLCODE","SQLSTATE","START",
			"TRAILING",
			"UPDATING","USING","VALUE","VARIABLE",
		]; 
		
		static immutable FB25_IMPORTANT_WORDS =
		[
			"ACCENT","ACTION","ACTIVE","AFTER","ALWAYS","ASCENDING",
			"AUTO","AUTONOMOUS","BACKUP","BEFORE",
			"BLOCK","BREAK","CALLER","CASCADE",
			"COLLATION","COMMENT","COMMITTED","COMMON","COMPUTED","CONDITIONAL",
			"DATA","DATEADD","DECODE","DESC","DESCENDING","DESCRIPTOR",
			"DIFFERENCE","DO","DOMAIN","ENTRY_POINT","EXCEPTION","EXIT","FILE","FIRST","FIRSTNAME",
			"FREE_IT","GEN_ID","GEN_UUID","GENERATED","GENERATOR","GRANTED","HASH","IGNORE","IIF","INACTIVE",
			"INPUT_TYPE","ISOLATION","LAST","LASTNAME","LEAVE","LENGTH","LEVEL","LIMBO","LIST","LOCK",
			"LPAD","MANUAL","MAPPING","MATCHED","MATCHING","MAXVALUE","MIDDLENAME",
			"MINVALUE","MODULE_NAME","NAMES","NEXT","NULLIF","NULLS","OPTION","OS_NAME","OUTPUT_TYPE",
			"OVERFLOW","OVERLAY","PAGE","PAGE_SIZE","PAGES","PLACING","PRESERVE",
			"PRIVILEGES","PROTECTED","READ","REPLACE","REQUESTS","RESERV","RESERVING","RESTART","RESTRICT",
			"RETAIN","RETURNING","REVERSE","RPAD","SCALAR_ARRAY","SCHEMA","SEGMENT","SEQUENCE",
			"SHADOW","SHARED","SINGULAR","SIZE","SKIP","SNAPSHOT","SORT","SOURCE","SPACE",
			"STABILITY","STARTING","STARTS","STATEMENT","STATISTICS","SUB_TYPE","SUSPEND",
			"TEMPORARY","TIMEOUT","TRANSACTION","TWO_PHASE","TYPE","UNCOMMITTED","UNDO",
			"WAIT","WORK","WRITE",
		]; 
		SyntaxKind sqlSyntaxOf(string s)
		{
			/+Opt: This is fucking slow+/
			s = s.uc; 
			if(FB25_CORE_KEYWORDS.canFind(s))	return skKeyword; 
			else if(FB25_SECURITY_WORDS.canFind(s))	return skIdentifier6; 
			else if(FB25_TYPES.canFind(s))	return skBasicType; 
			else if(FB25_AGGRFUNCTIONS.canFind(s))	return skAttribute; 
			else if(FB25_VARIABLES.canFind(s))	return skSymbol; 
			else if(FB25_OPERATORS.canFind(s))	return skSymbol; 
			else if(FB25_FUNCTIONS.canFind(s))	return skSymbol; 
			else if(FB25_RESERVED_WORDS.canFind(s))	return skIdentifier2; 
			else if(FB25_IMPORTANT_WORDS.canFind(s))	return skIdentifier3; 
			return skIdentifier1; 
		} 
		
		
	}
	
	static bool isGCNWord(string word)
	{
		static immutable data = 
		x"789C7D5C6B76DB3AAF9DCA1942E36475E51B8D962C4B0EAF69C9154507CDE82FDFC406E9FEE839D81B20003E05596CCF7659E67D188FEDAEA661BC5C
	FE3B4B66A09324D7C66CED984DF787F91E1F7DB635BFCC53CBB4664BDFEDF2D2EF721FA943F50CD5DAA15A43B5CA4C1DD39A6D7B43B446BBB1E70ED5
	1A9AB61BA6DB0DD376C374BBD146EE076E07BB3FD0B6CDD07633B46D86B69B21354348308657FDCB0DFDB3C2370EF5365E86CBF7B65F5AA6FA60DC7B
	87FB006ED9F6FB780C97B7DFC3971AE895EEB5E2EF6BCDCF3F54DF3D5D374A3FC20BEF8D6773FE7BCC2DE3D3E8B36E1850F1B5ED476B9ED9C63C6880
	B24D0AB69B827D9582059FE6D8F679E03E2B235A47052C1846D515C3C9F71EF981E48B45D328FFA1F9FB0FD5CFBF74DF5D653FD28B28AF22B4DEF5C5
	F486AF331FBD05F17D767B57BF0938984932CF4DFFE722F947D3F27ECAE27EAC125A017F7F6468F6E9C4AD03B612577BA6CAAC7BE29D13EBC5CAFA50
	4C1360D506CF4C1D71D23F1EB37BB43AE9FC98F7BB752B3459FA87DB21406C13C1C2350BD7B06C18212D1669917D6CEB85A6AFEBFB29B67B3B7DF6E8
	626CEC7DF6A27F72B31928301A7AC847BCE2AA67AAC45EBFDDB88CFBAEE63D43B5AA23CB66BE8FC37907F800B4CF7A1ECD3C8C5A03FFF4C83FC159C6
	05C6D81EF28C2BAE7AA64AAC7FF8A5910D626555655565D94C14885A855AD1D6A29665C1D77BC542AF845E09BD157AE69FA932AB6A5F54ED87AA7D50
	357F27F2BE67885A855AD1D6A29665017D2F58E895D02BA1B742CFFC335566CDCD952969D725C0356C4F32225AAC5B58B4B57D6D8C2DB19943FC6429
	306B2FF33E5FDC0EB56BD830E278D9E7F1721220B60CC01CBF3F401B896AE10FC6435DB84D392B22E00AD6EEFCBFDF45566F4CFE646278F423F48F8D
	CC58A6753258270CE69F4C446370ED6B61B6B02A4EE97BCC970623980557265E38167EA55BE99539E53EBFD5CF8F2EF3F9BDBBFA9CAD95EF5D1DF349
	A2D834223EC59C6136629223976739A3DF00D878260EDA72E767EEE6B36DF83FE699AF74CE647FFED174C2FE330AAC422F5BCB4A73EBD690DB50DDB3
	54372DE1AE25DCB624F62DF18D3BD3E3BF45BB4A8BBD9D0BECDF85805A2F124B93FCFADCE1A4A97F2317589A2C3D77CB0B7FE14D5C12AD917B399484
	34F26FE0024B13F7EA88501A18998DE964636436A6938D7F9116B8319163D41B1F2B33B29D8CACCCC8763222D17B62DD67AFC502B716EEFD46321F8C
	89AF8B028733B5C3F9FDCCE8F2A2D8E184697C81A88415616D27ACED87B5CC177B351418DAF1D74249E411C357C286FAE054930174FBAAB7F3A8F996
	6F183F93825C1BB3B56396F76A976DCDFDF66F98D66CE9BB5D5EFA0DC7404BF50CDD526FA9D6D01F070DD39AB94D2189D6C8B4D9996E76A6CDCE74B3
	F3C743C374CCDA31EC8F9F6D33B4DD0C6D9BA1ED6648CDC8100C0D3B321AA667E5F640CB7D00178F8E8609BBB8CBB2CD210E902EDB98C76DC729DBA4
	60BB29D8572958F0C98E938611ADF991D2527544F158E9901F4876F2810151F7F13AF3B305895510796303E94F052096AE59D8E48271AB1118BF6D81
	70CB1070F8711C18D3B8358DDBB651939D6DDCD8C60D956CAEE3F135EF1F8886B3C4C3A43BD4B035A46426891BDF53CFFBD4F73FF522F45A77DBB666
	5DAB9F0ED5B16B98C67DEB5D9A742C64F44E6C81BF041C1ED30DA84FA0665F2E5C18DA67A3D6253BF5BB9F89EEDDFF212073C6A9C15C574E0B2BB430
	E3FDA1670065616458479431A5F38513C424A0743B751C4F5DD753C7F9305D5AA6E32F90BDD61DAE6DDC69D984ED45ED07EDC46C5A769A9595C898D6
	4A1232CF4E9ADD2CDB2465B3A68D08D546EA056AE288364D03390CED2014E81F4A5C667BA760B62D22E7B119C6B309BFD305E9A2962523571257C966
	69AAE22DEBD38FF6F537FBF423FCF89C6772C56D55562A5BAD6F1D3B2099E5F7DED865AA589D98FA047C27CEA917E7D4C6398938E66BCF9D0F62648F
	6978ECDB79E6F2103FB304AA14081CF882D0F062810350E68A401260E40B090E40E94B030E40B9ED5C0655A80F0009B57BCA0342B5AB1C384025F4A8
	E98E85C85646B610D9CAC8C4FB44B953F9738793A6F5F8E527324D35C361463D7E13FA37AE5FE6B40C8254385B389BB87BF6E0A5C8A9C3CDDFAFCC67
	C4746FA07BABBA7D7E68358DF1C7BE6A64E6E39744B989436FA02BEEF6719DBE82303FB34510A3BAB9C9D2E1D2B036B7593A5CCFB4AEEB97775AA42A
	AEF2EEBD1649C735DFBD5822E9B05A7A974B249BF643FFDE48CB8735DABF3BD2F061AF74EF8F34746FCC5E0D98ED656C5F646C7B19DB17195367D448
	0C1B7BD3ED70E4DE0C7B74D7017D74D9CFCAF2D7C01EC9FDE25B9F19A651EBB4F2A7B8335C7D70BE9ABFA665C272B6261C2452E5FADFD108CA3F50D6
	1F41707CF597026E8C5092F8BF2DCC5486669A7E217C63F03961388703D4A34BCC0BF72D9F00518CE3E0C4FCA4773B7298FF20B0005293872BEF99D9
	756666D7836B0EA6D1BC8DE66DF4956BAEA8A9413577ADB9EB75AE6637E8C30D3A7183C46F90F90D52BF41EE3748FE06D9DF20FD1BE47F839C6F2CE9
	ED320F7338442733EB793AF2D46414BA7399C6E9CBAD6065A631AC7724E22E4C9CBFC4C541B8F25188EF3397B36E9E1EF3BEE8F93947B86EFB7DB8BB
	DC1C72D93DAEF72294EFA10F67B8ADD522D4583EB765E10FDB82424796E50D74FC31BB68F7CC4AA354E46C5931DAA6C7B17FCDFC76F195AB66D7C16D
	F4DB75DFEC236A1EB9A073F23E5F93CB04DC9F3D17B6F90E9C2B95F958BAE7081F1EB59AC3557DF3321FE1910AC79E3CEFC441274E3871B469F3E532
	A885B8C72781DF05FE103875258AA1D7DAD7AE85DD139B6F52D43B084E9AEFFB3CEA43DDE788B2946E1ED46FF64E2AA7483D44BCB4CC17C6F3D16527
	8C13F759334544D98943067406759721AF8BBBD5FE5E98E2C01650E81C77AD2F316B7D8B593BAF316BE73DC65F2FF0FFCDA3B96E7BD1EC8D03A092D5
	519479671767C557EBAAF5B4EDED0B95E0B2DDA9AA4F9C6D5B376F498F71BA0D5F5FDE227C9D4E8C6E19CD983F76BCDC47734B8E2B0C3EF76566D23E
	A79F7923B35937E8E9D831D3EEDEAEBE7077B564D8551DFA83D1582A745870228B05E38EB7BBB956E9CBED90808EE1FA706F8517F27F04937BC1A86D
	5924B346A27ABC29ADA3540E2D2FEF6A8B523DBE1250F77B39241DF53437F50822A5E331CC4985FE98317A9E83118E8B1C0F390EAE3E8DBB285FA308
	12139FEE81B5F97A6D7B0CE7F91A6A1641C7479D2F5F4BFF8E3D14B887FBFF345FC66304E03BE888E7BC1B1586EB7BF407FF45CF4976EF6A550A4FB2
	6367C44C0FB4D0D7DB1D99A7C426E3DB1C1E21DF7FF27B5D9042D6548F01AAE700750E02EA9C04541BD7B69DA64DCBCEA6E86E89967CEF91C263FCAE
	D452E1AB4E9FF65F4650533E2DF5E9B641FCF0029C6D13B1FD44ECCB442CFA655F985A4A3A809DD13F2F3AEC7B97FD106C2F2D189DE3E5C5F8979ABF
	FF50FDFC4BF7DD55F623BD88F22A0278EFDCD77EADFAFB2FDDCF3F952F22BE88F62AD2CB2821C2D3575CEFE1D80BA22BE2874921AE60712BF659EE5B
	27C96DE528A9A255451B4AB7EA609D9895075C63B9A6B6A974E12648AB186B755D7D297D66F06FBA6CF62CBFF946291D5ACFFAC3E8B3FE301A45FF93
	52CA36A3621650B0F43FB0F90492BBFCFBDAB3FCAAE62555B4F722E51FAF9EC3342B9DC6368A8C0D3126BDCF343DBCE45E0CDDDBAF31D9BEE2D8A8E2
	D832BEE456630F8AA507DC4C7133C5CD1437B3DCCC72335BCC1616736121171671610117166F61E116166D61C11616CBBDF1D6601E142B0FB899E266
	8A9B296E66B999E5662CE8C1831E3CE8C1831E3CE8C1831E3CE8C1831E3CE8C1826ADE53CD7BAA794F35EFA9E63DD5BCA79AF754F39E6ADE53F7F2CF
	825E79D02B0F7AE541AF3CE89507BDF2A0571EF4CA83F2E1D57C78351F5ECD8757F3E1D57C78351F5ECD8757F3E15DF9B8AD7CDC563E6E2B1FB7958F
	DB3A8337BEF156D8792B6CBD1556F00A4B788535BCC2B25B61DDADB0F056582B2B2C961556CB0A13BCC20CAF30C52BCCCA0AD3B2C2BC6CCC6E63561B
	B3E1BEB8A7036C14B351CC46311BCB6C2CB3A97371EC9647F3A8DA7904960A2C15582AB0B46069C1B246E7B1796416D7C0C96CE06836FC0435FC0835
	70DC1938EF0C9C4A068E2503878781D3C3C01E37B0C90D6C45037BD1E01237B8C60D2E6B83EBDAE05236B8960D2E5F83EBD7E09235B8660D2E5383EB
	D4F0C569F8EA3403B48236B07C0CAE1F33808E6B08A798708E092699609609A799709E09279A70A609A79A70AE09279B70B609A79B70BE494C388919
	2731E524E69CC4A493987512D34E62DE494C3C89992731F524E69E60F209669F066C89ED700190580134A096E948166F24AB3792E51B41FD866B0897
	1041094750C311147104551C41194750C7112FE46089C20A255ECB112FE6885773C4CB39E2F51CF1828EA0A2C3C58F6B9FA0A823A8EA08CA3A82BA8E
	A0B023A8EC084A3BDC5CB8B708AA3B82F28EA0BE2328F0082A3C82128FA0C6C3CD8B7B97A0CC23A8F3080A3D824A8FA0D423A8F5088A3D3C1CF06C20
	A8F7080A3E828A8FA0E423A8F9088A3E82AA0F0F1F3C7B080A3F82CA8FA0F423A8FD088A3F82EA8FA0FC23A8FF080A40820A90A00424A801098B4071
	628A0393B00E14C7A7383D094B4171968AA394B01A1407AB3857090B4271CA8A4396B0261447AE387189978570FAC2E14B0378047F079A296EA6B899
	E266969B596EC6660A4A4471C68B239EB04A242C1309EB44C24291B052242C15698024208592C05ABF4938B495C7C9569E23F6ECBF1E56701F193013
	034701CF30EA02A53E26642B7A3FE5A819C5DC1252D5CBFB29F73623FFA3CC2F49BC49A269F29E89DF1F3C4B871420164D879F7698B5F23D2C790B1D
	F4227C3646F34059A0B66589FDCDCD1EB7D0A866E408DFC402F1C9C23E6EE334D9BB243BF139292D6DCFD20ACBFDF81173BC3F9418057464515746E8
	A29EC3A2C83E922DC3C19A6161AFE7EB38FDE5CDDC62E6AD022C8DCC3496B38AE1A8DF8E135B8901E6EF4409FA8C6D81135A7FE4CF480905E38C2650
	7E46F4915130F568A63C04410A797A29773310CB72FE4A4B2288368B3A6DE2456FDB9EFC2499F3A1B78BDFC4D1A26CE720152D0CAD27EE8A98A1435F
	0AB57AAB78BCA19CDB4D959E2A7B67D6F762BD8F533EBB93CCF998E8EE87C7FFA98B9B7165BD098EB5BD8FEB010D23C15A45223451EB31EF8FF8353F
	5824E2F126B1CEBFC156E62998538BC1C709A7405FEAEA4872304F72C84FFB8661D1E9EDEA6BFF7BB1DAF2533848858395157E5FAFBF8D974B13CF7A
	692289E5076F8FC26FCFD17746A8CBED58A39DB1D07E87F67B6D5FD74E5D3A5E821EDCC74B31BA304E15AE6EE9824E1F1995D3DF23187D4E480B252D
	6C21EA9E49A8EC9984CB9EB98F17D6AE9E3405952C6D792A3954F65992337F67FCBDF2F45E682F5656555655D6563647A4EAA0B64FCB2FDC9C29DAE2
	470E1C55BFD96DF8EE116FA8A4C98F94DE38355F4AFA41ACACAAACAAACAD6C8AA3D6E221889555955595B5952D1EAA83DA3E0F80BF0E54B4C58F1800
	7F53A81825B75B5EF4FCA650448FDD3065B91DF484FB404F7903881109FE31FEEF02A502E2B330E539956010AB64F34116A4E8C9E64F49EC92110779
	4BD55B471CE4A51CAF21315B1C254F6CCCB55F0A2511BD31B7E053AB7C7AFB4B49CF72B5E8E9CEACF7222521DCD13997A7B8FFF74BB2C6897A5C6737
	56485065D4635EB4355F5EBEB14F9A09280E6C01F02DD011F5491CC154111EAE91D881A8675B02B602AA8EEAC64CA09A95F59C80E2A09A9565904099
	0D87C3FD170EA2A6596F757DEDD3039E4E0C8775E5710C17A46253B56AD1E3956960EDF87F776551BB39FC84A5D9F25C0FD67B788E5C2F6B7EB34D32
	E76370F30753AFB8E89307F387D9542DA4EA87C46F8BCF24C7A14BFB324B51998BFD38D466DAE779752B783FD4A1B675F830B96FA6CCA9296794F9B3
	E732278A8C0D99F979E39FEB13AE2035F652E154E154E1CA57F90CB8C6724DF55DE9C26174AEF01B00749E282869793F64038F4B6F02E01AC501CF32
	84E1CD92C6FF8D837311DD919BD0B1ABABBF0DBBE5A5E1DECDD7BCBB939C0C831C6CC23F3CC3D669C56EA17EE7738BCAFA28B7AD9EFE4ED47B15BDF4
	FFE2859B8C"; 
		__gshared 
		bool[string] aa; if(aa.empty) aa = assocArray((cast(string)(data.uncompress)).splitter(' '), true.repeat); return !!(word in aa); 
	} 
	bool isX64Word(string word)
	{
		static immutable data = 
		x"789C5D5B0BB6A3AA129D8A43B849F7EB75A7A3A2D16E256A49E9CDE85F7D81F45AC7DABB3E14888A06386DDB366D1BE858E980A60D3D1F3789C0C7A6
	921D018483F2D4A98B095BDE54648030F4064B0B27D321F6066E9957B1FC19FE7B0DB10598D91C031F51C4A69CD3C6A00AF3635B9A6EB8CFA3E9967E
	9C97857116D1B35CE10F039018A49CA2E9E806140B580298457002D00440F9DF89DAD3C148076970B55BD39DF447615CFD49193ED3DCF42DE5E8BBAB
	E9C3CEC7D0D049F624F8087C0CEBFB64EBB824981CDFDB49F445E5173E0E800EFE234269FBE5EA487C86E3DDF4D44FFDFAC656E520D0A95445FDCA5F
	2A555954AA125B03533B0353354934ED6560EA6260EA5B615300858F80BAD4B369F8A6360DE328F66EC34E57421114C174107D19D44F683A986EFED3
	FCA7F94FF39FEA8F5E41F41AA25711BD8EE89544AF257A35D1EB895E51F49AA25715BDAEF7113486895BC02D1AA301EA55D1891433EC22D57EB14C31
	27550A9942B16A89BB9F5E8E8F5F9DD37F89BDD799C31928744B33293B5D8FA3FFF16C7A3CC3FEE44A9400932D3CF92E16B2CD4ED4355B3013B58007
	83BBC04A41784226120CF3138213B5805BC0824BF5A5FE524BC95ED27BD92BF031348146B24023180F4161463EA8652C812508A7EA035F91C0176458
	57123430A94C229164E80EEA25C15F3F09F77E0D061C7A0E47C3E350DBF38DC16C6FC6E7BD3E9AB1ED80040D9D2CB666EC6818183B3889F613B9FA65
	B849CA833CDA933CEA433CDAC339FAD339DA73A9981419DEAB8859E526605280EAA14E904AB92358283D549222A73E8EC730A824D32CCD9E25FBAC19
	67293E6BC9994F655ED342326AF639CE274950B18954489D4A2AC7C596F060D15F2C87880CCB735038055E4F812840D79AE4A719A53A1294346ADFC5
	30D3551FE310596A0BE29BFDD0722F4618CE6D653CB93A02A98F909EAF716BCF36121CC3AA92DAB589E9A0C491721D70BEA9D59A0C688467D0943047
	11D2C3B01F140D727045568F7483D6259DC0AF4791874A524E2E94A49F935EC664D73169B727BB9257CB2777D39B79A4C79A84B54D91EECCF1D6660A
	882E376533FEB73C6F95DBA3790D27D033F11A9FDBBFED48176D9823EE5D6D708D7ABA6B267DED4FFADE9F96B3990E7A8113E84B7FD257BEDC1C723F
	50B750A7F001407EC59D10F8E858B01586839F1725E2BE1AEE723A1E2C7EB07893408EC66163172EDBCBA065DCFA59BCB8311ED42A164AF7E6774B7F
	43F3BBA33F829EFEEE4FF39BE820E4457FA42CF447407DFD9B5E8EBFF9CDF89B9EBCDFFCD4FDA633F91D195F7C3059F860F2A683CB001D948D54D2E8
	65F79BDE74BF0FA9815C9FE60F755D273288DC455E24A3D8A3D8E913479568DAAEA071AA1097B1826510B98B247B7C9F9DC820721749F6F7D1B1082C
	7616E70067E72438C92E294202A6793CE9F21B094E76271E7378CCE13187C7701EABCE2AB3AAACA214B7FE4FE784CF51080DE17FEE280D67306D57A0
	E85B5DEA5107DB97761A491CCD425D9C48AE770FAC011DE7BC0CFDF86A96A1E5831E137AB137CB48633CD191E82B9C2488CC4C1611D7D677CDB2D29D
	B9BCFB3F243817894E6410B98BE4081A76580C22A3C14780242C745071FA62A4BCFC3410604BD64F4FB7FDDA825C556AB9D19DC84D0F104B6009C229
	C7AACD5E67FE3666092C4138BBDF340CD2C8607813413E5A8E66E0107ED5C85DC422A44D70A661A433360BEECF5DB16DBC756F9C164D3169C249B5C5
	51AD16435FD1AA33114BA48F0CC756C9ACA081F1F4380B0333CBA9A118F7A7E6100B4893350A263B17589C68A0465E226F9552206D0612F021D7066D
	A09B9287327ED50491C0128483700A940159E4DDC4E1D5F07B871EBA86BAFE7D503912D0BCD3C987106A28CB20F26A36FA3CE84406916CE9FF000427
	572724B925A98547934D46934D461396A026C94197D3D4643ACB657EC5833006119164828124BE3A915A085F14ACBF8C3A2364E8173AE59DEB924FF3
	CE3018BAFD528493EE1E67ABB0D7D91906C3DD50CBCCB9CC6C65DE719C5FCD16E86364A38F2A11F4DC0B04855D81328C4F1AFF59326FFB9E25F7CF28
	CD52A4C15B91728DF420B1A477D5265F15DB18B5D86678F49BCA995E47469E4C60378BBCF23779AF6FFA4ADF26BD2A935D8949BB7EE247F40D8929C5
	05053095607E8E4124F3087C960C41615720DFCA97540A32A36172E3F1A053304D9C7752635223D7BCCABB77D37142408D498D498D1229CF6A27046E
	6EAE92DDC96524B8E5F2984B2D1F2FF5F1521F2FF5F1521F2FF5D15269090AD3212D6362980C1596A0A05AE252F4DCD1D18A082C79402518458865E4
	30BA42C7300E277D3D3989679BF9F94FA18F429F995E8571808E131B4C69EC1482C264D6C590819EBE4E2128B0514E86E52EA0921D079F0749E11274
	68D0B1A86447EA3A9141E42E12D404EA4FA626D3595EFC1AD8F80D4CF23AE6931E0B79ED4EEC56C65529DB0BE5EB256CC9814BF62E257091409844B4
	2AD532AA3485E2E9BDDD1CFD4207FF0023092CC91646E85A1A9D8EF072B202DBF93B8FE49F2331AC3D4BE1070F6CF44B781804F8CB53602738A157B9
	35C720C7C022AAFCB06471F231B288CDF1A65671EBF8FD79F0041027140445309D9B0C6B23C301FB18C546AF5EAABF01FE2C017ACFD3D19338F8B81B
	FE46A7BB0925842E24FDB600114A83C85DE4D5D027F24C03F8672046372C0BA19D08A13D0B612F114217114263AB52954EA52A52342A7FA9546551A9
	CA5BE42612447E588A59AC9BC46D6290009DC8224281FAC502FC9145B7C36385D7C3C95348A4917C10463FBDE027B3E7FF7E799CD2A7518E60BEF011
	58507F4E071FAC71EFD253B705056A0B7FD2C11FF97508FC6507FA6507FC6527D72D3476F9E4EAA9461711CE963A87FB965E5B70BE66127CE897255D
	6110D1890C22779194F6E400FFECE49784FE5CD25F4BFC880AE74AE889A4EF4EF80F64029150E71498DCDCE2FF80EFCD93FAEA4FDF9C61EBC6C72FCA
	C18C3E16149362323DA93E6E1AC90F3B376579F35B31331AC4981F037D11D333C69CEFDA414364D6F1D4AF8453BE51CF0FCF89269B4D4A369D94C23F
	743CE87836C9BF3D937E1DE9C841A76D04942C6EE10F2BFC39AEFAE3D218088BC518DDAA3F4505260535821A418D16A9FDED8C6D3A218DD58C34DA94
	345673D26893D2F8F7AC34CA375430DC0975761A6D7A1A757E1A75821ABB1EE8A9E28BF52C2A4CAAF077D5CAC1C6DC964DD982D984623BE8CAD1A070
	8E8FE7BFB5FAE3793FFFD27FFEA57FC5FFFAF91D4F7A1D3F7FA79FFF4A3FFF957EFE2BFDFC57FAF9AFF47CC58A42E7E553C1E873C1E893C1E8B3C1E8
	D3C1E8F3C1E813C2E833C2E853C2E873C2E893C2E8B3C298A7859D651B649BC7E50A63AE31E62A63AE33E64A63AE35E66A63AE5767739D651B649BC5
	5910DFE63A5D8C3A492CA0468BF419E2C22B3B547689D747577132543BBD8CE4AD5938DB7D6AD8D994997AE340ECC937B9A9E58657759B8AF2FEF6BD
	6B5F9D45277F8D59953AFB6C6CCFDE5402935BA75C7AF2A6979A84DD4E4B9154CA5489E8D3D39811C8B921E786DC4666B7D33D07A652C673EFB957F7
	DCAB7BEE559ED59E329B33CBDEE4C6E90921B36203673970CE8173CE3DE740C85EC85EC80921A7A92E4D751DEA0B515F89EA52549D5DF776DDDD557F
	970EAF7ABCEAD3BA53EB5EADBAABEEA5AA73EA3EA94EB13EC754EEF8546EF954EEF9542E5E2A572F95CB974A6FA7D2DDA9F477BABC9492D0D98F09D4
	650A81490104408DA0464E93BF0350963050D63070380E169469B83769A52008DAFBC998D86486585F25AEE8C85E69954F47F54A2B91739D64FE4A32
	7F2599BF92CC5F49B851F41B9DDED93D9FBF51509A16371213DB7CA76D5EE53D9A39140E959DBB4CBE2E1E3FA45B329F2A5EC5401503554CCEF37CFC
	C879984F15AF62A08A812AA6E4F9F12879884F15AF62A08A812A26E7E973C93EFB73E29C29A7C9E5E8E3A8EE1253A76FB50AAECFDBD4E95BAD83AB93
	3375FA56ABE03A52ED75DBEA86D5AD520E550C5431E031B9D9759BEB062B872A06AA9892C7CFA83E9DFA5C94431503554CCE53DF89459DBED52AB86E
	7F7DC715B50EAE1A59DF5645AD82EBC86CCFC66CC967A4A7E00F637E1663FD7065E5CB03950275D85702C8617ECE59996AA50E833A0CEAB02A9B754A
	56A65AA9C3A00E833AAC642BA94AD152CEE2AAFB372B53ADD4615087411D56B2951EA96EE3ACD4615087411D5665CB3D52DDCC59A9C3A00E833AAC64
	2BA94AD1524EE236FE85251F994EA7424B009400280192E1E83F529CD174309DFDAFF69C06FD1C769AADDBF84FE510ADF6ED5FBEBDF63DBECA3DBECA
	3DBECA3DAA729543ADC3496F5E312A9B32CB5EC85EC85E50EFDACA0249A653A125004A009400C9F0F77A2F7E2FF86259F1455BF2455BF3455BE9455B
	EA455DB3D5AF06E3FABE2F4AF1E8DBBE28396CAECACF75F9B92E3FD7E5E7BA3CB74497FAD0D7FAB05A4573CE0D770A4C6FB5DCDC83BAB6863A7F2EA0
	46EEB155A6630896A1E5D463E289025D741398144000D4086A94F24B4B2558E7C916024FA82B71684B7128AB70E8CB7068AB6D863F9ECE7EFD34961C
	F9D792B21C954AD4BF4264A90E6DAD0E6DB10E7DB50E6DB90E6DBD0EF3829D33B5C9929D93D69845E9FD270B73A8CB700293819F93AEC7A12EC5A12D
	BCA1ADBCA12FBA113979BE5B90A75CD66390BEA31FA4691D98A44852363AA02ECF094C0A20006A04354A7D3AD18DEBFD1E4701CA228B7428AB74B83D
	679E7483A13FC3974667B5FD0CDB258392332E208B77A8AB7702BBC2C560CB7898D7F1302FE4615EC9435DCA435DCB435DCC435BCD435BCE435FCF43
	5FD0435DD1435FD24359D31369100D5CDD150578B50F75990F75792F3859BBCC8A6DCF2C17C01C27269FC5E96A25D4CADA3DF72FFD7A7EF9BF9C9C33
	2F3712E5C56B86AD53080A3266F92A24FA3224FA3A249685482C2B91E84B91E86B91E88B91E8AB91589623B1AC470AB5A864E593154F6EB7C2026FE9
	4D82A020532A5DC56BFB5E712B6DA66445928527B75B98421C97596F5CE71C66F3C34EC0580A9998297954CA51C9A392475D9EEBCAB92ECF75E55C97
	E7BA72AECB735D966B38D6A7BE3C84CE99760A41617E764EB2652B0C9CED4E2E234B095B4ADC528C6E738BEB96E9F48A4FAFF8CC19CF9CF07CE670AB
	58407E5B779985CCF6CC348E17B3D156B3D196B3D1D6B371B3AF9750E89EE95EAC72CBF36BBA0B4EB2E532E29EE01E704FCAA5522E9672B9940BA42B
	C75D6EF3A8EC524F5EEA4659DCEE9C04C7DD08B8272387E8EA37DAF237DAFA37DA02386EB257263861CFDAF620A728649F325B8C156FE5AEFD57F65F
	97B16C324B2861217B43F8DF734A7BE64BE67676AB778F7F9514AA91B70C08F6F121E8762D7E27F327F35B0DB7F4AFAEE8A32DE92BEE86E64FE64FE6
	4FE6D7F26FEC9EAB929049676811EBB373129CEC4E3C86770B08DB3DCDEE062BB45B28787EF00AC043C16321075FEEBABB90D99E9987DD21DBAE1C77
	992DE52A53AE33E54A53AE35E56A53AEF7F2D371C32737E4931BF2C90DF9E4867C72433ED610D9DE80797F03FAC606B49D0D685B1B142D7431FB39CB
	763A6DB4EE7940DDE5D039094EB28BCBBE0F11E294E788872982E32D5511EC0A682AAA7EA87A9866DEC3BC52EBF13ED57A9A91EBB38FB80DFAF63C6D
	F872BE17BE577619C1606A3B85A06046C9352DEA5B8281E36E886EC06CB182C1D0ECAA59B3266B1221BA01B3C54315798387E17CEEAB2BC170F228AD
	41B67AA0EDF540DBEC81BADB036DBB07EA7E0F013433BA6ED1028776C9A15D72B4682ABA6E510A5AC361351C8B8115B21A0EABE1D01A781B096E3646
	83BE097427096E3E50DB5E12F4CD24B8D9C84D57302EEF57287417CADFEE02D2594282138F582F233107C51C15735894B8BC4505CB1E15AC36A960D9
	A582659B0A967D2A586D54C1B2530565138A4853C87DB4F125EB7E4AC008B8857F521CFDF6F8293142DC026EB198E7BF1643C42DE0168BE15F2FBA05
	86015413DF1052AF0D51366596BD90BD90BD523606D9AF2EA59D4F15AF62A08A812A46F2D8E617F4DD2FE8DB5FD0F7BFA06C7AB1DE305AAC50AC39D6
	7AC568B142B1E65869B46DCF50026EE11869286FF670366596BD90BD90BD5656C6262BADBCD87DC6A856BFBCFBB777FFF23EBECB3EBECB3EBECB3EEA
	B2B54BED34B6D8148B509D13613A17EB5CAC525EF7BEA0ED6F41EF4AEF49DBE982DEA1B93F6D770BDAA40FC3A40002A046502317E1A794430549F71D
	22462627ECF20D2198778460DE1282654FC8AD3FCE6FFD75CE5B5164EE8449E2B75823DB4BAE4EFE3DE0EAE25BC961FBC6AEE3E584F78D5D87EC18BB
	0EFE0DC37227995449ACDD6DF73E4E827E4FF33110A197C4DD0DAF3936F26F5537FDDA6DEED77076D8DC4B7B8AE81A1E3BB4A9DAD2DBF7D2D83F67E4
	FFCD50028E6C91390CFF5F0DC1DEC075FECF40276E0303D1B539DCEDFF077E98F244"; 
		__gshared 
		bool[string] aa; if(aa.empty) aa = assocArray((cast(string)(data.uncompress)).splitter(' '), true.repeat); return !!(word in aa); 
	} 
	
	//Todo: 261211: Use this for anything syntax related!
	struct LangWords
	{
		static: 
		mixin(
			(表([
				[q{/+Note: Category : ubyte+/},q{/+Note: Syntax+/},q{/+Note: Words[]+/}],
				[q{None},q{skIdentifier1},q{}],
				[q{DLangType},q{skBasicType},q{
					"void", "bool", "byte", "short", "int", "long", "ubyte", "ushort", "uint", 
					"ulong", "char", "wchar", "dchar", "float", "double", "real", 
					/+deprecated: "cdouble", "cent", "cfloat", "creal", "idouble", "ifloat", "ireal", "ucent"+/
					//common aliases:
					"string", "wstring", "dstring", "size_t", "sizediff_t", "ptrdiff_t", "noreturn",
					"File", "Path", "DateTime", "Date", "Time", "Object", "Vector", "Matrix", "Bounds",
					
					"vec2", "dvec2", "ivec2", "uvec2", "bvec2", "RG"	,"bounds1", "dbounds1", "ibounds1", 
					"vec3", "dvec3", "ivec3", "uvec3", "bvec3", "RGB"	,"bounds2", "dbounds2", "ibounds2", 
					"vec4", "dvec4", "ivec4", "uvec4", "bvec4", "RGBA" 	,"bounds3", "dbounds3", "ibounds3",
					"mat2", "mat2x2", "mat2x3", "mat2x4",  "dmat2", "dmat2x2", "dmat2x3", "dmat2x4", 
					"mat3", "mat3x3", "mat3x2", "mat3x4",  "dmat3", "dmat3x3", "dmat3x2", "dmat3x4", 
					"mat4", "mat4x4", "mat4x2", "mat4x3",  "dmat4", "dmat4x4", "dmat4x2", "dmat4x3",
					
					"__va_list", "__c_long", "__c_ulong", "__c_longlong", "__c_ulonglong", "__c_long_double"
				}],
				[q{DLangLiteral},q{skBasicType},q{"true", "false", "null", "super", "this"}],
				[q{DLangModifier},q{skAttribute},q{
					"abstract", "align", "auto", "const", "deprecated", "export", "extern", "final", "immutable", 
					"inout", "lazy", "nothrow", "out", "override", "package", "pragma", "private", "protected", 
					"public", "pure", "ref", "scope", "shared", "static", "__gshared", "__vector", "__simd", 
					"synchronized"
				}],
				[q{DLangSpecial},q{skAttribute},q{"__parameters", "__traits", "__rvalue", "__ctfeWrite", "typeid", "typeof", "__result", "__ctfe"}],
				[q{DLangAttribute},q{skAttribute},q{"@property", "@safe", "@trusted", "@system", "@nogc", "@live", "@disable", "@mustuse"}],
				[q{DLangControlFlow},q{skKeyword},q{
					"break", "case", "catch", "continue", "default", "do", "else", "finally", "for", "foreach", 
					"foreach_reverse", "goto", "if", "return", "switch", "throw", "try", "while", "with", "assert"
				}],
				[q{DLangDeclaration},q{skKeyword},q{
					"alias", "class", "delegate", "enum", "function", "import", "interface", "module", "struct", 
					"union", "asm"
				}],
				[q{DLangComptime},q{skIdentifier5},q{"unittest", "mixin", "template", "debug", "version", "invariant"}],
				[q{DLangOperator},q{skKeyword},q{"cast", "in", "is", "new" /+deprecated: "delete"+/}],
				[q{DLangMagicConstant},q{skDirective},q{
					"__FILE__", "__FILE_FULL_PATH__", "__MODULE__", "__LINE__", "__FUNCTION__", 
					"__PRETTY_FUNCTION__", "__DATE__", "__TIME__", "__TIMESTAMP__", "__VENDOR__", 
					"__VERSION__", "__EOF__"
				}],
				[],
				[q{CPreprocessor},q{skDirective},q{
					"#define", "#undef", "#if", "#ifdef", "#ifndef", "#else", "#elif", "#endif", 
					"#error", "#warning", "#pragma", "#line", "#include"
				}],
				[q{CPredefinedMacros},q{skDirective},q{"__STDC__", "__STDC_VERSION__", "__cplusplus", "__func__"}],
				[],
				[q{GLSLType},q{skBasicType},q{
					"sampler1D", "sampler2D", "sampler3D", "samplerCube", "sampler2DArray", "samplerBuffer", 
					"isampler1D", "isampler2D", "isampler3D", "isamplerCube", 
					"usampler1D", "usampler2D", "usampler3D", "usamplerCube"
				}],
				[q{GLSLModifier},q{skAttribute},q{
					"attribute", "uniform", "varying", "buffer", "coherent", "volatile", "restrict", 
					"readonly", "writeonly", "layout", "centroid", "flat", "smooth", "noperspective", 
					"patch", "sample", "subroutine", "lowp", "mediump", "highp", "precision", "precise"
				}],
				[q{GLSLControlFlow},q{skKeyword},q{"discard" }],
				[q{GLSLSpecialValues},q{skIdentifier2},q{
					"gl_VertexID", "gl_InstanceID", "gl_Position", "gl_PointSize", "gl_ClipDistance", 
					"gl_PatchVerticesIn", "gl_PrimitiveID", "gl_InvocationID", "gl_in", "gl_TessLevelOuter", 
					"gl_TessLevelInner", "gl_out", "gl_TessCoord", "gl_PrimitiveIDIn", "gl_FragColor", 
					"gl_FragCoord", "gl_FragDepth", "gl_FrontFacing", "gl_PointCoord", "gl_SamplePosition", 
					"gl_SampleMaskIn", "gl_Layer", "gl_ViewportIndex", "gl_SampleMask"
				}],
				[q{GLSLPreprocessor},q{skDirective},q{"#version", "#extension"}],
				[],
				[q{ArduinoModifier},q{skAttribute},q{
					"alignas", "alignof", "constexpr", "const_cast", "decltype", "dynamic_cast", "explicit", 
					"friend", "inline", "mutable", "noexcept", "register", "reinterpret_cast", 
					"static_assert", "static_cast", "thread_local", "virtual"
				}],
				[q{ArduinoOperator},q{skSymbol},q{
					"and", "and_eq", "bitand", "bitor", "compl", "not", "not_eq", "or", "or_eq", 
					"xor", "xor_eq", "sizeof", "operator"
				}],
				[q{ArduinoLiteral},q{skBasicType},q{"nullptr" }],
				[q{ArduinoDeclaration},q{skKeyword},q{"namespace", "typedef", "typename", "using"}],
				[q{ArduinoType},q{skBasicType},q{"wchar_t", "char16_t", "char32_t", "signed", "unsigned", "__int24", "__uint24"}],
				[q{ArduinoPreprocessorMacro},q{skDirective},q{"__AVR__", "__AVR_ATmega328P__", "__arm__", "__SAM3X8E__", "__XTENSA__"}],
				[q{ArduinoCompilerExtension},q{skDirective},q{"__attribute__", "__asm__", "__inline__", "__restrict__", "__typeof__", "__builtin_avr_delay_cycles"}],
				[q{ArduinoMemoryQualifier},q{skDirective},q{"__flash", "__progmem__", "__memx"}],
				[q{VLangKeyword},q{skKeyword},q{
					"as", "atomic", "defer", "fn", "go", "lock", "match", "mut", 
					"none", "pub", "rlock", "select", "spawn", "unsafe"
				}],
				[],
				[q{VLangBuiltInConstant},q{skDirective},q{"@FILE", "@LINE", "@FN", "@MOD", "@VEXE", "@VHASH", "@VMOD_FILE", "@VROOT"}],
				[q{VLangComptime},q{skIdentifier5},q{
					"$if", "$else", "$for", "$when", "$embed_file", "$tmpl", "$env", "$compile_error", 
					"$compile_warn", "$dump", "$pkgconfig", "$vweb", "$option", "$result", "$fetch", "$is"
				}],
				[q{VLangPreprocessor},q{skDirective},q{"#flag" }],
				[],
				[q{SLangKeyword},q{skKeyword},q{
					"associatedtype", "extension", "func", "get", "implements", "internal", "let", 
					"params", "property", "set", "unorm", "var"
				}],
				[q{SLangSpecialValues},q{skIdentifier2},q{
					"SV_ClipDistance", "SV_CullDistance", "SV_Coverage", "SV_Depth", "SV_DepthGreaterEqual", 
					"SV_DepthLessEqual", "SV_DispatchThreadID", "SV_DomainLocation", "SV_GroupID", "SV_GroupIndex", 
					"SV_GroupThreadID", "SV_GSInstanceID", "SV_InnerCoverage", "SV_InsideTessFactor", "SV_InstanceID", 
					"SV_IsFrontFace", "SV_OutputControlPointID", "SV_PointSize", "SV_Position", "SV_PrimitiveID", 
					"SV_RenderTargetArrayIndex", "SV_SampleIndex", "SV_StencilRef", "SV_Target", "SV_TessFactor", 
					"SV_VertexID", "SV_ViewportArrayIndex"
				}],
			]))
			.GEN_enumTable
		); 
		
		/+
			Todo: This ain't work here: /+Structured: mixin((expr).調!(GEN_enumTable)); +/  WHY the fuck???!!!
			I guess it is because circular import het <-> het.parser. het requires this for JSON reader.
		+/
		
		Category categoryOf(string word)
		{
			static makeAA()
			{ Category[string] aa; foreach(i, words; categoryWords) foreach(word; words) aa[word] = (cast(Category)(i)); return aa; } 
			static immutable aa = makeAA; if(auto a = word in aa) return *a; else return Category.None; 
		} 
		SyntaxKind syntaxOf(string word)
		=> categorySyntax[categoryOf(word)]; 
	} 
}version(/+$DIDE_REGION D Parser+/all)
{
	struct CodeLocation
	{
		File file /+Note: Case Sensitive.  Must be the correct case.+/; 
		int lineIdx, columnIdx, mixinLineIdx; 
		uint moduleHash; 
		
		this(string file_, int lineIdx_, int columnIdx_=0, int mixinLineIdx_=0)
		{
			file 	= file_,
			lineIdx 	= lineIdx_,
			columnIdx 	= columnIdx_,
			mixinLineIdx 	= mixinLineIdx_; 
			recalcModuleHash; 
		} 
		
		this(string s_)
		{
			//example: onlineapp.d-mixin-4(4,4)
			
			version(/+$DIDE_REGION+/none) {
				static rx = ctRegex!(`^([^\-\(]*)(?:\-mixin\-([0-9]+))?(?:\( *([0-9]+) *(?:, *([0-9]+))? *\) *)?$`); 
				auto m = s.matchFirst(rx); 
				if(m.length)
				{
					file 	= m[1].File,
					mixinLineIdx 	= m[2].to!int.ifThrown(0),
					lineIdx 	= m[3].to!int.ifThrown(0),
					columnIdx 	= m[4].to!int.ifThrown(0); 
				}
			}
			
			/+Opt: examine which is faster: regex or manual+/
			
			try
			{
				auto s = s_.strip; 
				if(s.length && s.back==')')
				{
					const i = s.countUntil('('); //Opt: count from the back.
					if(i>=0)
					{
						auto lc = s[i+1..$-1].splitter(','); 
						if(!lc.empty) { lineIdx = lc.front.strip.to!int; lc.popFront; }
						if(!lc.empty) columnIdx = lc.front.strip.to!int; 
						s = s[0..i]; 
					}
				}
				
				auto p = s.split("-mixin-"); 
				while(p.length>1)
				{
					mixinLineIdx = p.back.to!int; 
					p.popBack; 
					/+
						Todo: It only remembers the FIRST mixin line in the chain. 
						Should handle mixin chains differently.
						Currently it's not handled, just displayed.
						It could be a supplemental message like: "mixed in from" ...
					+/
				}
				if(p.length==1)
				file = File(p.front); 
			}
			catch(Exception e)
			{
				WARN("Can't decode CodePosition: "~s_.quoted); 
				this = typeof(this).init; 
			}
			
			recalcModuleHash; 
		} 
		
		
		void recalcModuleHash()
		{ moduleHash = file.fullName.xxh32; } 
		
		bool opCast(T:bool)() const
		{ return cast(bool)file; } 
		
		int opCmp(in CodeLocation b) const //case sens!!!
		{
			return 	cmp(file.fullName, b.file.fullName)
				.cmpChain(cmp(lineIdx, b.lineIdx))
				.cmpChain(cmp(columnIdx, b.columnIdx))
				.cmpChain(cmp(mixinLineIdx, b.mixinLineIdx)); 
		} 
		
		bool opEquals(in CodeLocation b) const //case sens!!!
		{
			return 	file.fullName == b.file.fullName &&
				lineIdx == b.lineIdx &&
				columnIdx == b.columnIdx &&
				mixinLineIdx == b.mixinLineIdx; 
		} 
		
		size_t toHash() const
		{ return file.fullName.hashOf(only(lineIdx, columnIdx, mixinLineIdx).hashOf); } 
		
		
		bool isMixin() const
		{ return !!mixinLineIdx; } 
		
		string lineText() const
		{ return (lineIdx ? format!"(%d)"(lineIdx) : ""); } 
		
		string lineColText() const
		{
			if(lineIdx && columnIdx) return format!"(%d,%d)"(lineIdx, columnIdx); 
			return lineText; 
		} 
		
		string mixinText() const
		{ return isMixin ? "-mixin-"~mixinLineIdx.text : ""; } 
		
		string toString() const
		{ return file.fullName ~ mixinText ~ lineColText; } 
		
	} 
	
	//Todo: editor: mouse back/fwd navigalas, mint delphiben
	//Todo: 8K, 8M, 8G should be valid numbers! Preprocessing job...
	
	//global thing to share compiler specific paths stuff
	struct DPaths
	{
		   //Todo: Path-osra atirni
		static __gshared: 
		/*
			  string installPath = `c:\D\dmd2\`; //todo: it's not good for LDC2
				string stdPath()				 { return installPath~`src\phobos\`; };
				string etcPath()				 { return installPath~`src\phobos\`; };
				string corePath()	    { return installPath~`src\druntime\src\`; };
				string libPath()	    { return installPath~`windows\lib\`; } //todo: 64bit DPaths.libPath
		*/
		
			//LDC 64bit paths
			string installPath = `c:\D\ldc2\`; 
			string stdImportPath()  
		{ return installPath~`import\`; } 
			string stdPath()				
		{ return stdImportPath~`std\`; } 
			string etcPath()				
		{ return stdImportPath~`etc\`; } 
			string corePath()	   
		{ return stdImportPath~`core\`; } 
			string ldcPath()				
		{ return stdImportPath~`ldc\`/+it's only the ldc specific lib!!!+/; } 
			string libPath()				
		{ return installPath~`lib64\`; } 
		
			string[] systemPaths()
		{ return [stdPath, corePath, etcPath, ldcPath]; } 
			string[] importPaths; 
			string[] allPaths()
		{ return importPaths ~ systemPaths; } 
		
			void init()
		{ importPaths.clear; } 
		
			void includeDelimiters()
		{
			foreach(ref p; importPaths)
			p = includeTrailingPathDelimiter(p); 
		} 
		
			void addImportPath(string path)
		{
			path = path.strip; 
			if(path.empty)
			return; 
			foreach(p; importPaths)
			if(samePath(path, p))
			return; 
			importPaths ~= path.includeTrailingPathDelimiter; 
		} 
		
			void addImportPathList(string paths)
		{
			foreach(path; paths.split(';'))
			{ addImportPath(path); }
		} 
		
			string getImportPathList()
		{
			includeDelimiters; 
			return importPaths.join(";"); 
		} 
		
			bool isStdFile(in File f)
		{ return f.fullName.isWild(stdImportPath~"*"); } 
	} 
	
	/// This is a nicer looking version than syntaxHighLight, but it lacks a lot of functionality.
	struct BracketHierarchyProcessor
	{
		public: 
			string fileName; //for error report
			string errorStr; 
			bool wasError() const
		{ return errorStr!=""; } 
		
			string process(string fileName, ref Token[] tokens)
		{
			this.fileName = fileName; 
			queue = null; 
			tokenStringLevel = 0; 
			errorStr = ""; 
			
			foreach(ref t; tokens)
			{
				process(t); 
				if(wasError)
				break; 
			}
			finalize; 
			return errorStr; 
		} 
		
		private: 
			struct QueueRec
		{
			Token* startToken; 
			bool isTokenString; 
			int endOp; 
		} 
		
			QueueRec[] queue; //ending prackets land here
			int tokenStringLevel; //greater than 0 means inside a tokenstring
		
			void addError(Token* token, string err)
		{
			if(!wasError && err!="")
			{ errorStr = format("%s(%s:%s): %s", fileName, token.line, token.posInLine, err); }
		} 
		
			void process(ref Token t)
		{
			if(isClosingBracket(t))
			{
				if(queue.empty)
				{ addError(&t, format(`Unpaired closing bracket "%s".`, t.source)); }else if(t.id!=queue.back.endOp)
				{ addError(&t, format(`Unpaired closing bracket "%s". Expected "%s".`, t.source, opStr(queue.back.endOp))); }else
				{
					if(queue.back.isTokenString)
					tokenStringLevel--; 
					queue.popBack; 
				}
			}
			
			t.level = queue.length.to!int; 
			t.isTokenString = tokenStringLevel>0; 
			
			if(int eb = endingBracketOf(t))
			{
				bool isTS = t.id==optokenString; 
				queue ~= QueueRec(&t, isTS, eb); 
				if(isTS)
				tokenStringLevel++; 
			}
		} 
		
			void finalize()
		{
			if(queue.length)
			with(queue.back)
			{ addError(startToken, format(`Closing bracket expected: "%s".`, opStr(endOp))); }
		} 
		
			static bool isClosingBracket(ref Token t)
		{
			if(t.kind!=TokenKind.operator)
			return false; 
			switch(t.id)
			{
				case oproundBracketClose: case opsquareBracketClose: case opcurlyBracketClose: return true; 
				default: return false; 
			}
		} 
			static int endingBracketOf(ref Token t)
		{
			if(t.kind!=TokenKind.operator)
			return 0; 
			switch(t.id)
			{
				case oproundBracketOpen: return oproundBracketClose; 
				case opsquareBracketOpen: return opsquareBracketClose; 
				case opcurlyBracketOpen: case optokenString: return opcurlyBracketClose; 
				default: return 0; 
			}
		} 
		
			unittest
		{
			bool test(string text)
			{
				Token[] tokens; 
				auto err = tokenize("", text, tokens); 
				BracketHierarchyProcessor bhp; 
				return bhp.process("", tokens)==""; 
			} 
			assert(test("a")); 
			assert(test("{}[]()q{}")); 
			assert(test("{((a))[()]}")); 
			assert(!test("}")); 
			assert(!test("(}")); 
			assert(!test("{")); 
		} 
	} 
	struct ModuleFullName
	{
		string[] identifiers; 
		string fullName() const
		{ return identifiers.join('.'); }; 
		string fileName() const
		{ return identifiers.length ? identifiers.join('\\')~".d" : ""; }; 
	} 
	
	struct ImportBind
	{ string alias_, name; } 
	
	struct ImportDecl
	{
		ModuleFullName name; 
		string alias_; 
		bool isPublic, isStatic; 
		ImportBind[] binds; 
		
		private bool nameStartsWith(string s) const
		{ return name.identifiers.length && name.identifiers[0]==s; } 
		bool isStdModule () const
		{ return nameStartsWith("std"); } //Todo: make these automatic from list like "std, etc, ldc, code"
		bool isEtcModule () const
		{ return nameStartsWith("etc"); } 
		bool isCoreModule() const
		{ return nameStartsWith("core"); } 
		bool isLdcModule () const
		{ return nameStartsWith("ldc"); } 
		bool isUserModule() const
		{ return !isStdModule && !isCoreModule && !isEtcModule && !isLdcModule; } 
		
		File resolveFile(Path mainPath, string baseFileName, bool mustExist) const //returns "" if not found. Must handle outside.
		{
			const fn = name.fileName; 
			string[] paths	= (
				 isStdModule	? [DPaths.stdPath] 
							: isEtcModule	? [DPaths.etcPath] 
							: isCoreModule	? [DPaths.corePath]
							: isLdcModule	? [DPaths.ldcPath]
								: [mainPath.fullPath]
			)
				~ DPaths.importPaths; 
			string s; 
			
			foreach(p; paths)
			{
				s = includeTrailingPathDelimiter(p)~fn; 
				if(File(s).exists)
				return File(s).actualFile; //it's a module
				s = File(s).otherExt("").fullName ~ `\package.d`; 
				if(File(s).exists)
				return File(s).actualFile; //it's a module
			}
			
			
			const err = "Module not found: "~fn~"  referenced from: "~baseFileName; 
			if(mustExist)	raise(err); 
			else	WARN(err); 
			
			return File.init; 
		} 
	} 
	
	//Todo: This must be realized with a table and include the help text too.
	enum BuildMacroCommand { exe, dll, res, def, win, compile, link, ldclink, run, import_, release, debug_, single, ldc} 
	static immutable validBuildMacroCommands = EnumMemberNames!BuildMacroCommand.map!(a=>a.withoutEnding('_')).array; 
	
	class Parser
	{
			//Todo: This should use the new StructureParser, not the old Tokenizer.
			
			string fileName, source; 
			Token[] tokens; 
		
			string[] buildMacros; 
			string[] todos; 
			ImportDecl[] importDecls; 
		
			string errorStr; 
			bool wasError() const	
		{ return errorStr!=""; } 
			private void error(string err)	
		{
			if(err)
			errorStr = join2(errorStr, "\n", err); 
		} 
			private void error(Token* t, string err)	
		{
			if(err)
			error(format("%s(%d:%d): %s", fileName, t.line, t.posInLine, err)); 
		} 
		
			//stats
			int sourceLines()    
		{ return tokens.empty ? 0 : tokens[$-1].line+1; } 
		
			//1. Tokenize
			void tokenize(string fileName)
		{ tokenize(fileName, File(fileName).readText); } 
			void tokenize(string fileName, string source)
		{
			this.fileName = fileName; 
			this.source = source; 
			
			buildMacros = []; 
			importDecls = []; 
			todos = []; 
			tokens = []; 
			errorStr = ""; 
			
			//Tokenizing
			auto tokenizer = scoped!Tokenizer; 
			string tokenizerError = tokenizer.tokenize(fileName, source, tokens); 
			if(tokenizerError!="")
			error(tokenizerError); 
			
			//Bracket Hierarchy
			if(!wasError)
			{
				BracketHierarchyProcessor bhp; 
				error(bhp.process(fileName, tokens)); 
			}
			
			//build macros //*compile //*run, etc
			collectBuildMacrosAndTodos(buildMacros, todos); 
			
			//find all import declarations
			importDecls = collectImports; 
		} 
		
		private: /////////////////////////////////////////////////////////////////////
		
		
			//parser functionality
			auto extractUntilOp(int idx, int opEnd)
		{
			if(idx>=tokens.length)
			return null; 
			Token*[] res; 
			int level = tokens[idx].level; 
			for(; idx<tokens.length; idx++)
			{
				auto act = &tokens[idx]; 
				if(act.isComment)
				continue; 
				if(act.level<level)
				return null; //lost the scope too early
				if(act.isOperator(opEnd))
				return res; //gotcha
				res ~= act; //accumulate
			}
			return null; //can't find opEnd
		} 
		
			auto findAllKeywordIndices(int kw, bool insideTokenStringsToo = false)
		{
			int[] res; 
			foreach(i, ref t; tokens)
			{
				if(t.isTokenString && !insideTokenStringsToo)
				continue; 
				if(t.isKeyword(kw))
				res ~= i.to!int; 
			}
			return res; 
		} 
		
			auto findFirstKeywordIndex(int kw, bool insideTokenStringsToo = false)
		{
			foreach(i, ref t; tokens)
			{
				if(t.isTokenString && !insideTokenStringsToo)
				continue; 
				if(t.isKeyword(kw))
				return i.to!int; 
			}
			return -1; 
		} 
		
			//parse all module imports in the file   //todo: errol syntax highlight
			auto collectBuildMacrosAndTodos(out string[] macros, out string[] todos) //updates Token.isBuildCommant
		{
			//Todo: Multiline Todo: is NOT recognized by this preprocessor
			//Todo: Only slashcomment todos are recognized by this preprocessor
			/+
				Note: It is better to keep do the detection here, because 
				it collects all the todos for the compiled project, not just the opened structured files in DIDE.
			+/
			auto 	rxTodo 	= rtRegex!(`\/\/todo:(.*)`, `gi`),
				rxOpt	= rtRegex!(`\/\/opt:(.*)`, `gi`),
				rxBug	= rtRegex!(`\/\/bug:(.*)`, `gi`); 
			
			foreach(ref cmt; tokens)
			{
				if(cmt.isComment)
				{
					if(cmt.source.startsWith("//@"))
					{
						auto 	line 	= cmt.source[3..$],
							command 	= line.wordAt(0).lc; 
						if(validBuildMacroCommands.canFind(command)/+valid buildmacro command?+/)
						{ cmt.isBuildMacro = true; macros ~= line; }
					}else
					{
						auto s = cmt.source[2..$].stripLeft; 
						foreach(kw; ["todo:", "bug:", "opt:"])
						if(s.map!toLower.startsWith(kw))
						{
							s = s[kw.length..$]; 
							if(s.startsWith(' ')) s = s[1..$]; //strip optional space after keyword
							if(cmt.source[1].among('+', '*')) s = s[0..$-2]; //strip closing comment token
							
							foreach(line; s.splitter('\n').map!strip.filter!"a.length".enumerate)
							{
								todos ~= 	i`$(fileName)($(cmt.line+1),$(cmt.posInLine+1)): `.text /+source location+/~
									((line.index==0)?(i`$(kw.capitalize) $(line.value)`.text/+main comment+/) :(i`       $(line.value)`.text/+supplemental comment+/)); 
							}
							
							break; 
						}
					}
				}
			}
		} 
		
			//parser stuff////////////////////////////////////////////////////////////////////////
			int actIdx; 
			Token* sym; //act symbol
			bool eof; 
			Token nullToken; 
		
			void seek(int n)
		{
			actIdx = n; 
			while(actIdx<tokens.length && tokens[actIdx].isComment)
			actIdx++; //skip comments
			eof = actIdx>=tokens.length; 
			sym = eof ? &nullToken : &tokens[actIdx]; 
		} 
		
			bool nextSym()
		{
			if(!eof)
			{ seek(actIdx+1); return true; }else
			{ return false; }
		} 
		
			bool acceptKw(int kw)
		{
			bool b = sym.isKeyword (kw); if(b)
			nextSym; return b; 
		} 
			bool acceptOp(int op)
		{
			bool b = sym.isOperator(op); if(b)
			nextSym; return b; 
		} 
		
			//Todo: ezt megcsinalni, hogy kozos id-je legyen az operatoroknak meg a keyworokdnek is
			void expectKw(int kw)
		{
			if(sym.isKeyword (kw))
			nextSym; else
			error(format(`"%s" expected.`, kwStr(kw))); 
		} 
			void expectOp(int op)
		{
			if(sym.isOperator(op))
			nextSym; else
			error(format(`"%s" expected.`, opStr(op))); 
		} 
		
			auto expectIdentifier()
		{
			if(!sym.isIdentifier)
			error("Identifier expected. "~format(`%s(%d,%d): %s`, fileName, sym.line+1, sym.posInLine+1, sym.source)); 
			auto s = sym.source; 
			nextSym; 
			return s; 
		} 
		
			auto expectIdentifierList(int opSeparator)
		{
			string[] res; 
			do
			{ res ~= expectIdentifier; }while(acceptOp(opSeparator)); 
			return res; 
		} 
		
			//end of parser stuff/////////////////////////////
		
			//find the module keyword and get the full module name.
			public auto getModuleFullName()
		{
			 string res; 
			 auto idx = findFirstKeywordIndex(kwmodule); 
			 if(idx>=0)
			{
				 idx++; 
				 while(idx<tokens.length && tokens[idx].isComment)
				idx++; 
				 while(idx<tokens.length && (tokens[idx].isIdentifier || tokens[idx].isOperator(opdot)))
				{
					 res ~= tokens[idx].source; 
					 idx++; 
				}
			}
			 return res; 
		} 
		
			//parse all module imports in the file
			auto collectImports()
		{
			//Todo: public/static/private imports
			ImportDecl[] res; 
			
			auto importTokensIndices = findAllKeywordIndices(kwimport, true); 
			foreach(idx; importTokensIndices)
			{
				
				seek(idx); 
				if(acceptKw(kwimport) && sym.isIdentifier/+Ignore string imports.+/)
				{
					nextModule: 
					res.length++; 
					auto decl = &res.back; 
					
					//[alias =] module[full]name
					auto sl = expectIdentifierList(opdot); 
					
					if(acceptOp(opassign))
					{
						//alias
						if(sl.length>1)
						error(`Alias cannot contain multiple identifiers.`); 
						decl.alias_ = sl[0]; 
						decl.name.identifiers = expectIdentifierList(opdot); 
					}else
					{ decl.name.identifiers = sl; }
					
					if(acceptOp(opcomma))
					{
						//has more modules
						goto nextModule; 
					}else if(acceptOp(opcolon))
					{
						//current module has bindings
						nextBind: 
						decl.binds.length++; 
						auto bind = &decl.binds.back; 
						
						auto s = expectIdentifier; 
						if(acceptOp(opassign))
						{
							//bind alias
							bind.alias_ = s; 
							bind.name = expectIdentifier; 
						}else
						{ bind.name = s; }
						
						if(acceptOp(opcomma))
						{
							//has more binds
							goto nextBind; 
						}
					}
					expectOp(opsemiColon); 
				}
			}
			
			return res; 
			
			/+
				Todo: unittest would save my time...
				/+Highlighted: import a;+/
				/+Highlighted: import a, b, c;+/ ← the regression
				/+Highlighted: import x = a.b, y = c;+/  ← alias + multi
				/+Highlighted: import a : f, g;+/ and /+Highlighted: import a : x = f;+/
				/+Highlighted: import "str", a;+/ ← string guard
				/+Highlighted: import a, somemodule.deep.name: bind;+/
				/+Code: import (s);+/
			+/
		} 
		
		
		
	} 
}version(/+$DIDE_REGION+/all)
{
	struct StructureScanner
	{
		static: 
		
		///This version of startsWith() stops at the first needle, not returning the shortest needle (phobos version).
		///The result is 0 based.  -1 means not found.
		
		alias startsWithToken =
		//startsWithToken_X86
		startsWithToken_SSE42; 
		
		enum utils = /+Note: These can be injected into a function code with a local 'scanner'.+/
		q{
			string peek() => ((scanner.empty)?(""):(scanner.front.src)); 
			void skipWhite() { scanner.find!((a)=>(!a.src.all!isWhite)); } 
			auto expect(string[] a...) { const r = a.countUntil(peek); enforce(r>=0, a.text~" expected."); scanner.popFront; return r; } 
		}; 
		
		sizediff_t startsWithToken_X86(string[] tokens)(string s)
		{
			static foreach(tIdx, token; tokens)
			{
				{
					//Opt: slow linear search. Should use a char map for the first char. Or generate a switch statement.
					if(startsWith(s, token))
					return tIdx; 
				}
			}
			return -1; 
		} 
		
		sizediff_t startsWithToken_SSE42(string[] tokens_)(string s)
		{
			//Empty token ("") handing.
			static if(tokens_.canFind(""))
			{
				static assert(tokens_.back=="", `Empty token ("") is not at the end of tokens.`); 
				enum tokens = tokens_[0..$-1]; 
				static assert(!tokens.canFind(""), `Only one empty token ("") allowed.`); 
				enum DefaultResult = tokens.length; 
			}else
			{
				enum tokens = tokens_; 
				enum DefaultResult = -1; 
			}
			
			static if(tokens.length==1)
			{
				//trivial case: only 1 token
				return (cast(ubyte[])s).startsWith(cast(ubyte[])tokens[0]) ? 0 : DefaultResult; 
			}
			else
			{
				//own version of startsWith is dealing with ubytes instead of codepoints.
				static bool startsWith(string s, string what)
				{ return .startsWith(cast(ubyte[])s, cast(ubyte[])what); } 
				
				//simple tokens are 1 byte long and no other tokens are starting with them.
				static bool isSimple(string tk)
				{ return tk.length==1 && tokens.filter!(t => t.startsWith(tk)).walkLength==1; } 
				static string i2str(T)(T i)
				{ return text(cast(char)(i.to!ubyte)); } 
				static immutable 	simpleTokens	= tokens.filter!isSimple.array,
					charSet	= tokens.map!"ubyte(a[0])".array.sort.uniq.array; 
				
				//generate arrays based on charSetIndex
				enum GEN(alias trueFun, alias falseFun) = charSet.map!i2str.map!(a => simpleTokens.canFind(a) ? a.unaryFun!trueFun : a.unaryFun!falseFun).array; 
				enum tokensStartingWith(alias tk) = tokens.filter!(a => startsWith(a, tk)); 
				static immutable 	simpleIdx 	= GEN!(tk => tokens.countUntil(tk)	, tk => -1 /+Note: It's complex, not DefaultResult. +/		),
					complexSubTokens	= GEN!(tk => string[].init	, tk => tokensStartingWith!tk.map!(a => a[1..$])	.array	),
					complexSubTokenIndices	= GEN!(tk => sizediff_t[].init	, tk => tokensStartingWith!tk.map!(a => tokens.countUntil(a))	.array	); 
				
				//debug dump of tables
				static if(0)
				{
					pragma(msg, format!"%s (%2d%s): %s"("tokens"	, tokens.length, DefaultResult>=0 ? "+empty" : "", tokens.join("  ").quoted	)); 
					enum charSetInfo = GEN!(tk => tk.quoted, tk => tokensStartingWith!tk.text); 
					pragma(msg, charSetInfo.enumerate.map!(e => format!"  %2d %s"(e.index, e.value)).join('\n')); 
					pragma(msg, format!"  Default: %d"(DefaultResult), " ", DefaultResult>=0 ? tokens_[DefaultResult] : ""); 
				}
				
				//do the actual processing
				if(s.length)
				{
					const cIdx = charSet.countUntil(cast(ubyte)s[0]); //Opt: <- pcmpestri
					if(cIdx>=0)
					{
						 //Todo: slow
						//first check for simple indices
						auto tIdx = simpleIdx[cIdx]; 
						if(tIdx>=0)
						return tIdx; 
						
						//then call complex tokens. This is compile time recursion.
						sw: switch(cIdx)
						{
							static foreach(i, subTokens; complexSubTokens)
							static if(subTokens.length)
							{
								case i: {
									auto sIdx = startsWithToken!subTokens(s[1..$]); 
									if(sIdx>=0)
									return complexSubTokenIndices[i][sIdx]; 
								}
								break sw; 
							}
							
							default: 
						}
					}
				}
				return DefaultResult; 
			}
		} 
		
		//detect the validity of a C Preprocessor Macro definition.
		bool shouldIgnoreCMacro(string src, size_t pos, size_t len)
		{
			if(len==1 && src[pos]=='#')
			{
				bool inComment; 
				outer: //it must backtract until the prev newLine, skipping /**/ comments.
				for(long i = (cast(long)(pos))-1; i>=0; --i)
				{
					const ch = src[i]; 
					if(inComment)
					{ if(ch=='*' && src.get(i-1)=='/') { inComment = false; --i; }}
					else
					{
						if(ch=='/' && src.get(i-1)=='*')	{ inComment = true; --i; }
						else if(ch.among(' ', '\t', '\v'))	continue; 
						else if(ch.among('\n', '\r'))	break outer; 
						else return true/+This can be a concat operator. Ignore it!+/; 
					}
				}
				const ch = src.get(pos+1); 
				const valid = ch.isAlpha; //to the right there must be a keyword
				return !valid /+Ignore if invalid!+/; 
			}
			return false /+It's something else so don't ignore!+/; 
		} 
		
		size_t skipUntilTokens(string[] tokens)(string s)
		{
			//This is an optimization skip, it's not a problem if it not skipping because of alignemt requirements not met.
			static assert(tokens.all!"a.length"); 
			static immutable charSet = tokens.map!"ubyte(a[0])".array.sort.uniq.array; 
			
			enum EnableSSE = (常!(bool)(1)); 
			enum sseLengthLimit = 16; //SSE vector size limit
			
			static if(EnableSSE && charSet.length <= sseLengthLimit)
			{
				/+Opt: This is only a bit faster: 6.9s vs 7.5s+/
				
				//generate charSetVector: It contains all the chars the tokens can start with.
				static immutable ubyte16 charSetVector = mixin(charSet.padRight(0, sseLengthLimit).text); 
				
				auto remaining = s.length, p0 = s.ptr, p = p0; 
				while(remaining>=16)
				{
					/+
						Note: this padding solves the unaligned read from a 
						4k page boundary at the end of the string. No masked reads needed.
					+/
					const tmp = __asm!size_t(
						//no 16byte align needed.
						"pcmpestri $5,$3,$1"
						//   0   1  2   3  4  5
						, "={RCX},x,{RAX},*p,{RDX},i,~{flags}", 
						charSetVector, charSet.length, p, remaining, 0
					); 
					p += tmp; 
					if(tmp<16)
					break;  //Opt: Carry Flag signals if nothing found
					remaining -= tmp; 
				}
				return p-p0; 
			}
			else
			{
				//reference version
				return s.length - (cast(ubyte[])s).findAmong(charSet).length; 
			}
		} 
		
		/// Find the first location index and the token index in the string. 
		/// Returns s.length if can't find anything.
		/// If the token is marked with tmPreserve, then it will not skip it. (slashComment for example)
		struct IndexOfTokenResult
		{
			//Opt: int instead of size_t
			sizediff_t	tokenIdx=-1; //0based
			size_t	tokenLen, tokenStartIdx; 
			
			bool valid() const
			{ return tokenIdx>=0; } 
			auto opCast(b : bool)() const
			{ return valid; } 
			auto tokenEndIdx() const
			{ return tokenStartIdx+tokenLen; } 
		} //Opt: int-tel kiprobalni size_t helyett.
		
		auto indexOfToken(string[] tokens)(string s, size_t startIdx)
		{
			assert(startIdx<=s.length); 
			
			static if(!tokens.equal([""]))
			{
				//special case: [""] means: take everything, seek to the end.
				static assert(tokens.all!"a.length"); 
				
				do
				{
					//FastSkip
					static if(1)
					{
						const skipCnt = skipUntilTokens!tokens(s[startIdx..$]); 
						//print("QQ", skipCnt); static int cnt; if(cnt++==20) readln;
						///skipCnt.HIST!(20)+/
						startIdx += skipCnt; 
					}
					
					//check the tokens at startIdx
					const tIdx = startsWithToken!tokens(s[startIdx..$]); 
					if(tIdx>=0)
					return IndexOfTokenResult(tIdx, tokens[tIdx].length, startIdx); 
				}
				while(startIdx++ < s.length); 
			}
			
			//return a physical eof: 	Seek to the very end of the string, tokenLength is 0
			//idx is the index of "\0" if that token is searched, othewise -1.
			enum NullTokenIdx = tokens.countUntil("\0"); 
			return IndexOfTokenResult(NullTokenIdx, 0, s.length); 
		} 
		
		//StructureScanner //////////////////////////////////////////////////
		
		enum ScanOp
		{
			push, pop, 	//enter exit structure levels 
			trans, 	//transition, stays on the same level, but structure state can be changed
			content, 	//unstructured contents inside the structure hierarchy
			error,	//generated by @Error("tokens")
			error_underflow, 	//stack was empty when a pop or trans occured
			error_stopped1,
			error_stopped2,
			error_qString,
			error_unclosed,
		} 
		
		struct ScanResult
		{
			ScanOp op; 
			string src; 
			@property bool valid() const
			{ return op < ScanOp.error; } 
		} 
		
		enum isScannerRange(R) = isInputRange!R && is(ElementType!R==ScanResult); 
		
		mixin template prologue()
		{
			static: 
			struct Transition
			{
				string token; 
				State dstState; 
				enum Op : ubyte {trans, push, pop, ignore, error} 
				Op op; 
				@property bool isTrans() const { return op==Op.trans; } 
				@property bool isPush() const { return op==op.push; } 
				@property bool isPop() const { return op==Op.pop; } 
				@property bool isIgnore() const { return op==Op.ignore; } 
				@property bool isError() const { return op==Op.error; } 
				
				string toString() const
				{
					const ot = op.text.capitalize; 
					if(isTrans || isPush) return format!"%s(%s, %s)"(ot, token.quoted, dstState); 
					return format!"%s(%s)"(ot, token.quoted); 
				} 
			} 
			
			auto Trans(string s, State dst, Transition.Op op = Transition.Op.trans)
			{
				return s.predSwitch(
					""	, [Transition(""	, dst, op)],	 //s=="" means take ALL chars from src
					" "	, [Transition(" "	, dst, op)],	 //space character is special
					s.split(' ').map!(t => Transition(t, dst, op)).array
				); 
			} 
			
			auto Push(string s, State dst) { return Trans(s, dst, Transition.Op.push); } 
			auto Pop(string s) { return Trans(s, State.init, Transition.Op.pop); } 
			auto Ignore(string s) { return Trans(s, State.init, Transition.Op.ignore); } 
			auto Error(string s) { return Trans(s, State.init, Transition.Op.error); } 
			
			
		} 
		
		
		mixin template epilogue()
		{
			static: 
			import std.concurrency : Generator, yield; //Ali Cehreli Fiber presentation: https://youtu.be/NWIU5wn1F1I?t=1624
			
			auto scanner(string src)
			{ return new Generator!(StructureScanner.ScanResult)({ scan(src); }); } 
			
			auto scan(string src)
			{
				with(StructureScanner)
				{
					enum log = (常!(bool)(0)); 
					
					static if(__traits(compiles, initialState))	State[] stack = [initialState]; 
					else	State[] stack = [State.init]; 
					
					ref State state()	
					{ return stack.back; } int stackLen()	
					{ return cast(int)stack.length; } 
					version(/+$DIDE_REGION Delimited string literals+/all)
					{
						string getQStringId()
						{
							//backTrack on `src` which was already advenced forward.
							enum MaxLen = 128; 
							auto s = (src.ptr-MaxLen)[0..MaxLen]; 
							return s.retro.byDchar.until('"').array.retro.strip.text; 
						} string fetchQString(string id)
						{
							const postfix = '\n'~id~'"'; 
							if(const foundLen = src.find(postfix).length)
							{
								const content = src[0..$-foundLen]; 
								src = src[content.length+postfix.length .. $]; //advance
								return content.withoutEnding('\r'); 
							}return ""; 
						} 
						string fetchCWD() {
							string cwd; if(src.length && src[0].among('c', 'w', 'd'))
							{ cwd = src[0].text; src = src[1 .. $]; /+advance+/}return cwd; 
						} 
					}
					
					while(src.length)
					{
						swState: 
						final switch(state)
						{
							static foreach(caseState; EnumMembers!State)
							{
								case caseState: 
								{
									static immutable	transitions	 = StateTransitions[caseState],
										tokens	 = transitions.map!"a.token".array; 
									static if((常!(bool)(0)))
									pragma(msg,i"$(caseState): $(transitions.enumerate.map
!(a => a.index.text~" "~a.value.token.quoted).join("   "))".text.注); 
									
									
									static if(log)
									{
										print("------------------------------------"); 
										print("SRC:", EgaColor.yellow(src.take(30).text.quoted)); 
										print("State:", state, "Stack:", stack.retro); 
										print("Looking for:", transitions.map!"a.token"); 
									}
									
									//terminal node
									
									static if(transitions.length)
									{
										auto match = indexOfToken!tokens(src, 0); 
										
										//skip ignored tokens
										enum hasIgnoredTransitions 	= transitions.countUntil!(t => t.isIgnore)>=0,
										hasCMacros 	= __traits(compiles, { static assert(EnableCMacroDetection==true); }); 
										static if(hasIgnoredTransitions || hasCMacros)
										{
											bool shouldIgnore()
											{
												if(match)
												{
													static if(hasIgnoredTransitions)
													if(transitions[match.tokenIdx].isIgnore) return true; 
													static if(hasCMacros)
													if(shouldIgnoreCMacro	(src, match.tokenStartIdx, match.tokenLen)) return true; 
												}
												return false; 
											} 
											
											while(shouldIgnore)
											match = indexOfToken!tokens(src, match.tokenEndIdx); 
										}
										
										if(log)
										print(match); 
										if(match)
										{
											//found something
											auto	contents 	= src[0..match.tokenStartIdx],
												tokenStr 	= src[match.tokenStartIdx..match.tokenEndIdx]; 
											//tokenStr: the actual token from the string. The last "" is detected as "\0"
											
											src = src[match.tokenEndIdx..$]; //advance
											with(transitions[match.tokenIdx])
											{
												assert(!isIgnore, "Ignored tokens must be already skipped before this point."); 
												
												if(contents.length)
												yield(ScanResult(ScanOp.content, contents)); 
												
												//Todo: This is getting ridiculously big. It is inlined in every case. Must extract and refactor.
												
												//update stack
												if(isPush)
												{
													stack ~= dstState; 
													yield(ScanResult(ScanOp.push, tokenStr)); 
												}
												else
												{
													//pop or trans. Both needs a non-empty stack.
													if(isError)
													{
														yield(ScanResult(ScanOp.error, tokenStr ~ src)); 
														return; 
													}
													if(stack.length >= ((isPop)?(2):(1)))
													{
														if(isPop)
														{
															stack.popBack; 
															yield(ScanResult(ScanOp.pop, tokenStr)); 
														}
														else
														{
															//transition
															if(
																tokenStr=="" && src=="" 
																&& dstState.text=="unstructured"
															)
															{
																state = dstState; 
																/+This is a meaningless transition at the very end.+/
																/+Todo: Find the cause of this.+/
															}
															else if(
																/+Delimited string handling+/
																tokenStr.among("\n", "\r\n")
																&& state.text	=="qStringBegin"
																&& dstState.text	=="qStringMain"
															)
															{
																state = dstState; 
																const 	qId 	= getQStringId, 
																	content 	= fetchQString(qId); 
																yield(ScanResult(ScanOp.content, content)); 
																stack.popBack; const cwd = fetchCWD; 
																yield(ScanResult(ScanOp.pop, qId~`"`~cwd)); 
																/+
																	No error handling, 
																	a bad Delimited String Literal trashes it anyways
																+/
															}
															else if(
																hasCMacros &&//slashCommand in CMacro
																(
																	tokenStr=="//"
																	&& state.text	=="cMacro"
																	&& dstState.text 	=="slashComment"
																)
															)
															{
																static if(hasCMacros)
																{
																	yield(ScanResult(ScanOp.pop, tokenStr[0..0])); 
																	state = dstState; 
																	yield(ScanResult(ScanOp.push, tokenStr)); 
																}
															}
															else
															{
																state = dstState; 
																//These are unhandled transitions.
																WARN(ScanResult(ScanOp.trans, tokenStr), state.text); 
																yield(ScanResult(ScanOp.trans, tokenStr)); 
															}
														}
													}
													else
													{
														yield(ScanResult(ScanOp.error_underflow, tokenStr ~ src)); 
														return; 
													}
												}
											}
										}
										else
										{
											yield(ScanResult(ScanOp.error_stopped1, src)); 
											return; 
											/+assert(0, format!"Scanner error: Find nothing in state %s, and \0 is not even handled."(caseState));+/
										}
										break swState; //break from case
									}
									else
									{
										yield(ScanResult(ScanOp.error_stopped2, src)); 
										return; 
										/+
											static assert(caseState.among(State.pop, State.ignore, State.eof), 
												format!"Scanner State graph error: %s should reach State.eof."(caseState));
										+/
									}
								}
							}
						}
					}
					
					//Handle valid EOF after a // slashComment for example.
					if(src.empty && stack.length>=2)
					sw: switch(stack.back)
					{
						static foreach(s; EnumMembers!State)
						static if(StateTransitions[s].any!(t => t.token=="\0" && t.isPop))
						{ case s: stack.popBack; yield(ScanResult(ScanOp.pop, "\0")); break sw; }
						default: 
					}
					
					if(
						stack.length>1//Todo: this is not a complete error check
					)
					yield(ScanResult(ScanOp.error_unclosed, "Unclosed structure: "~stack.text)); 
				}
			} 
		} 
		//testing ///////////////////////////////////
		
		void test_validity(alias Scanner)()
		{
			auto _間=init間; 
			string res; 
			foreach(f; Path(`c:\d\ldc2\import\std`	).files("*.d", true) /+~ Path(`c:\d\libs\het`	).files("*.d")+/)
			{
				auto src = f.readText; 
				auto scanner = Scanner(src); 	
				size_t size, hash; 
				scanner.each!((a){
					size += a.src.length; 
					hash = a.src.hashOf(hash); 
				}); 
				res ~= format!"%10d %016x %s\n"(size, hash, f.fullName); 
			}
			((0x28150899FD657).檢(0x1D64BFDEAC48D)); 
			print("hash =", res.hashOf); 
			enforceDiff(3757513907, res.hashOf, "StructureScanner functional test failed."); 
		} 
		
		void test_speed(alias Scanner)()
		{
			auto files	= Path(`c:\d\ldc2\import\std`	).files("*.d", true)
				~ Path(`c:\d\libs\het`	).files("*.d"); 
			
			Time[2] totalTime = 0*second;  size_t[2] totalBytes; 
			foreach(file; files)
			{
				const src = file.readText; 
				static foreach(i; 0..2)
				{
					{
						size_t actBytes; 
						T0; 
						static if(i==0)
						{ { auto sc = new SourceCode(src); actBytes = sc.tokens.map!"a.source.length".sum; }}
						static if(i==1)
						{ { actBytes = Scanner(src).map!"a.src.length".sum; }}
						totalTime[i] += DT; 
						totalBytes[i] += src.length; 
						static if(i==1)
						if(actBytes!=src.length)
						ERR("StructureScanner is FUCKED UP:", i, file, actBytes, src.length); 
					}
				}
			}
			string measurement(int i)
			{
				const bps = totalBytes[i]/totalTime[i].value(second); 
				return (bps/1024^^2).format!"%.1fMiB/s"; 
			} 
			print(
				"Benchmark: ", 
						" old:", measurement(0), 
						" new:", measurement(1), 
						" gain:", EgaColor.yellow((totalTime[0].value(second)/totalTime[1].value(second)).format!"%.2fx"), 
						" Data: ", totalBytes[0].shortSizeText!1024.format!"%siB", 
						" Time(new):", siFormat("%.3fs", totalTime[1])
			); 
		} 
		
		void test_visual(alias Scanner)()
		{
			T0; 
			auto src = File(`c:\d\libs\het\`~`com`~`.d`).readText;           	DT.print; 
			auto scanner = Scanner(src); 	DT.print; 
			scanner.walkLength; 	DT.print; 
			{ cast(void)(new SourceCode(src)); }	DT.print; 
			print(src.length); 
			
			
			scanner = Scanner(src); 
			
			if(1)
			scanner	.take(80)
					//.filter!(a => !a.src.isWild(`*:\*`)) //a file neveket nem mutatom
					.each!((a){
				with(StructureScanner.ScanOp)
				with(EgaColor)
				write(
					a.op.predSwitch(
						content	, ltWhite	(a.src),
						push	, ltBlue	(a.src),
						pop	, ltGreen	(a.src),
						trans	, ltCyan	(a.src)
							, gray	(a.src) 
					)
				); 
					
				
			}); 
			
			
			print("\n--------------------------DONE------------------------------"); 
		} 
		
		void test(alias Scanner)()
		{
			test_validity!Scanner; 
			test_speed!Scanner; 
			test_visual!Scanner; 
		} 
		
		string test_extractStateGraph(Scanner)(bool flip=false)
		{
			string[] members, transitions; 
			static foreach(st; EnumMembers!(Scanner.State))
			{
				members ~= st.text; 
				transitions ~= Scanner.StateTransitions[st].map!text.join("\t, "); 
			}
			
			if(!flip)
			return format!q{enum State {%s} }("\n"~members.join(",\n")~"\n") ~ "\v\n" ~
			format!q{enum stateTransitions = [%s]; }("\n"~transitions.join(",\n")~"\n") ~ "\n"; 
			else
			return (members.map!`"/+note:"~a~"+/"`.join("\t"))~"\n"~
			(
				mixin(求map(q{i=0},q{<transitions.map!"a.split('\t').length".maxElement},q{
					(
						mixin(求map(q{j=0},q{<members.length},q{
							auto s = transitions[j].split('\t').get(i).withoutStarting(',').strip; 
							if(s=="") s = " "; 
							return s; 
						}))
					).join('\t')
				}))
			).join('\n'); 
		} 
		
	} 
	alias ScanOp = StructureScanner.ScanOp; 
	alias ScanResult = StructureScanner.ScanResult; 
	alias isScannerRange(R) = StructureScanner.isScannerRange!R; 
	
	alias DLangScanner = StructureScanner_DLang.scanner; 
	struct StructureScanner_DLang
	{
		mixin((
			(表([
				[q{/+Note: Enter+/},q{/+Note: State+/},q{/+Note: Transitions+/},q{/+Note: Leave+/},q{/+Note: EOF handling+/}],
				[q{"{"},q{structuredBlock},q{Error("] )") ~ EntryTransitions},q{"}"},q{EOF}],
				[q{"("},q{structuredList},q{Error("] }") ~ EntryTransitions},q{")"},q{EOF}],
				[q{"["},q{structuredIndex},q{Error(") }") ~ EntryTransitions},q{"]"},q{EOF}],
				[q{"q{"},q{structuredString},q{Error("] )") ~ EntryTransitions},q{CWD(`}`)},q{EOF}],
				[],
				[q{"//"},q{slashComment},q{Pop(NewLineTokens)},q{},q{Pop(EOFTokens)}],
				[q{"/*"},q{cComment},q{},q{"*/"},q{EOF}],
				[q{"/+"},q{dComment},q{Push("/+", dComment)},q{"+/"},q{EOF}],
				[],
				[q{"'"},q{cChar},q{Ignore(`\\ \'`)},q{CWD(`'`)},q{EOF}],
				[q{`"`},q{cString},q{Ignore(`\\ \"`)},q{CWD(`"`)},q{EOF}],
				[q{`r"`},q{rString},q{},q{CWD(`"`)},q{EOF}],
				[q{"`"},q{dString},q{},q{CWD("`")},q{EOF}],
				[],
				[q{`q"/`},q{qStringSlash},q{},q{CWD(`/"`)},q{EOF}],
				[],
				[q{`q"{`},q{qStringCurly},q{Push("{", qStringCurlyInner)},q{CWD(`}"`)},q{EOF}],
				[q{},q{qStringCurlyInner},q{Push("{", qStringCurlyInner)},q{`}`},q{EOF}],
				[q{`q"(`},q{qStringRound},q{Push("(", qStringRoundInner)},q{CWD(`)"`)},q{EOF}],
				[q{},q{qStringRoundInner},q{Push("(", qStringRoundInner)},q{`)`},q{EOF}],
				[q{`q"[`},q{qStringSquare},q{Push("[", qStringSquareInner)},q{CWD(`]"`)},q{EOF}],
				[q{},q{qStringSquareInner},q{Push("[", qStringSquareInner)},q{`]`},q{EOF}],
				[q{`q"<`},q{qStringAngle},q{Push("<", qStringAngleInner)},q{CWD(`>"`)},q{EOF}],
				[q{},q{qStringAngleInner},q{Push("<", qStringAngleInner)},q{`>`},q{EOF}],
				[],
				[q{`q"`},q{qStringBegin},q{Trans(NewLineTokens, qStringMain)},q{},q{EOF}],
				[q{},q{qStringMain},q{/+Delimited String Literals are handled inside scan()+/},q{},q{EOF}],
				[],
				[q{`x"`},q{hexString},q{},q{CWD(`"`)},q{EOF}],
				[],
				[q{`i"`},q{interpolatedCString},q{Push("$(", interpolationBlock) ~ Ignore(`\\ \" \$`)},q{CWD(`"`)},q{EOF}],
				[q{"i`"},q{interpolatedDString},q{Push("$(", interpolationBlock)},q{CWD("`")},q{EOF}],
				[q{"iq{"},q{interpolatedStructuredString},q{Error("] )") ~ EntryTransitions},q{CWD(`}`)},q{EOF}],
				[q{"$("},q{interpolationBlock},q{Error("] }") ~ EntryTransitions},q{")"},q{EOF}],
				[],
				[q{},q{unstructured},q{Trans("", unstructured)},q{},q{}],
			]))
		) .GEN!q{
			GEN_StructureScanner
			(
				q{
					enum NewLineTokens 	= "\r\n \r \n \u2028 \u2029",
					EOFTokens 	= "\0" /+"\x1A" not supported because pcmpstri limit.+/,
					EOF 	= Trans(EOFTokens, State.unstructured)
					/+Note: This is NOT the place to implement __EOF__ handling.+/; 
					
					string CWD(string s)
					{
						//append all string literal character size specifiers to a token
						return s.split(" ").map!((a)=>([a~"c", a~"w", a~"d", a])).join.join(" "); 
					} 
				}
			)
			
			/+
				Enter	A single /+Code: string+/ literal or nothing.  The are used to generate 
					EntryTransitions. These tokens can start scopes from structural blocks.
				State	The /+Code: identifier+/ of the enum member.
				Transitions 	An expression of type /+Code: Transition[]+/
						Error(sym)	If symbol is found, the scanning stops and an error raised.
						Ignore(sym)	Step over these symbols, do nothing.
						Trans(sym, state)	If symbol found, it will transition to the new state.
						Push(sym, state)	If symbol found, enters a new nested scope.
						Pop(sym)	If symbol found, exists the current scope.
						sym	Can be a single symbol or multiple symbols 
						separated by space.
							If the symbol is an empty string, it means the 
							whole remaining text.
							Examples: /+Code: "+" "+= +"+/ //the order is important.
				Leave	An expression of a symbol string.  It's generates a Pop() transition.
				EOF handling 	An expression of type /+Code: Transition[]+/.
			+/
		}); 
	} 
	
	bool isValidDLang(string src)
	{ return DLangScanner(src).all!"a.valid"; } 
	
	bool isValidDLang_singleToken(string src)
	{
		auto r = DLangScanner(src); 
		if(!r.empty && r.front.valid)
		{ r.popFront; return r.empty; }
		return false; 
	} 
	
	bool isSingleDComment(string src)
	{
		return src.length>=4 && src.startsWith("/+") && src.endsWith("+/") 
		&& src.isValidDLang_singleToken/+Opt: Redundant DLang scanning.+/; 
	} 
	
	
	alias DDocScanner = StructureScanner_DDoc.scanner; 
	struct StructureScanner_DDoc
	{
		mixin((
			(表([
				[q{/+Note: Entry+/},q{/+Note: State+/},q{/+Note: Transitions+/},q{/+Note: Leave+/},q{/+Note: EOF handling+/}],
				[q{},q{line},q{EntryTransitions ~ Trans(NewLineTokens~" \0", line)},q{},q{}],
				[q{"$("},q{element},q{EntryTransitions},q{`)`},q{}],
				[q{"`"},q{inline},q{Pop(NewLineTokens~" \0")},q{"`"},q{}],
			]))
		) .GEN!q{GEN_StructureScanner(q{enum NewLineTokens 	= "\r\n \r \n \u2028 \u2029"; })}); 
	} 
	
	version(none /+Note: This is just an example. Use het.fromJSON()!+/)
	struct StructureScanner_JSON
	{
		mixin(
			(
				(表([
					[q{/+Note: Enter+/},q{/+Note: State+/},q{/+Note: Transitions+/},q{/+Note: Leave+/}],
					[q{"{"},q{object},q{Error("] )") ~ EntryTransitions ~ Trans(": ,", object)},q{"}"}],
					[q{"["},q{array},q{Error(") }") ~ EntryTransitions ~ Trans(",", array)},q{"]"}],
					[q{"'"},q{sqString},q{Ignore(`\\ \'`)},q{`'`}],
					[q{`"`},q{dqString},q{Ignore(`\\ \"`)},q{`"`}],
				]))
			).調!GEN_StructureScanner
		); 
	} 
	
	
	
	
	
	
	
	alias DLangScanner_V2 = StructureScanner_DLang_V2.scanner; 
	
	struct StructureScanner_DLang_V2
	{
		mixin((
			(表([
				[q{/+Note: Enter+/},q{/+Note: State+/},q{/+Note: Transitions+/},q{/+Note: Leave+/},q{/+Note: EOF handling+/}],
				[q{"{"},q{structuredBlock},q{Error("] )") ~ EntryTransitions},q{"}"},q{EOF}],
				[q{"("},q{structuredList},q{Error("] }") ~ EntryTransitions},q{")"},q{EOF}],
				[q{"["},q{structuredIndex},q{Error(") }") ~ EntryTransitions},q{"]"},q{EOF}],
				[q{"q{"},q{structuredString},q{Error("] )") ~ EntryTransitions},q{CWD(`}`)},q{EOF}],
				[],
				[q{"//"},q{slashComment},q{Pop(NewLineTokens)},q{},q{Pop(EOFTokens)}],
				[q{"/*"},q{cComment},q{},q{"*/"},q{EOF}],
				[q{"/+"},q{dComment},q{Push("/+", dComment)},q{"+/"},q{EOF}],
				[],
				[q{"'"},q{cChar},q{Ignore(`\\ \'`)},q{CWD(`'`)},q{EOF}],
				[q{`"`},q{cString},q{Ignore(`\\ \"`)},q{CWD(`"`)},q{EOF}],
				[q{`r"`},q{rString},q{},q{CWD(`"`)},q{EOF}],
				[q{"`"},q{dString},q{},q{CWD("`")},q{EOF}],
				[],
				[q{`q"/`},q{qStringSlash},q{},q{CWD(`/"`)},q{EOF}],
				[],
				[q{`q"{`},q{qStringCurly},q{Push("{", qStringCurlyInner)},q{CWD(`}"`)},q{EOF}],
				[q{},q{qStringCurlyInner},q{Push("{", qStringCurlyInner)},q{`}`},q{EOF}],
				[q{`q"(`},q{qStringRound},q{Push("(", qStringRoundInner)},q{CWD(`)"`)},q{EOF}],
				[q{},q{qStringRoundInner},q{Push("(", qStringRoundInner)},q{`)`},q{EOF}],
				[q{`q"[`},q{qStringSquare},q{Push("[", qStringSquareInner)},q{CWD(`]"`)},q{EOF}],
				[q{},q{qStringSquareInner},q{Push("[", qStringSquareInner)},q{`]`},q{EOF}],
				[q{`q"<`},q{qStringAngle},q{Push("<", qStringAngleInner)},q{CWD(`>"`)},q{EOF}],
				[q{},q{qStringAngleInner},q{Push("<", qStringAngleInner)},q{`>`},q{EOF}],
				[],
				[q{`q"`},q{qStringBegin},q{Trans(NewLineTokens, qStringMain)},q{},q{EOF}],
				[q{},q{qStringMain},q{/+Delimited String Literals are handled inside scan()+/},q{},q{EOF}],
				[],
				[q{`x"`},q{hexString},q{},q{CWD(`"`)},q{EOF}],
				[],
				[q{`i"`},q{interpolatedCString},q{Push("$(", interpolationBlock) ~ Ignore(`\\ \" \$`)},q{CWD(`"`)},q{EOF}],
				[q{"i`"},q{interpolatedDString},q{Push("$(", interpolationBlock)},q{CWD("`")},q{EOF}],
				[q{"iq{"},q{interpolatedStructuredString},q{Error("] )") ~ EntryTransitions},q{CWD(`}`)},q{EOF}],
				[q{"$("},q{interpolationBlock},q{Error("] }") ~ EntryTransitions},q{")"},q{EOF}],
				[],
				[q{"#"},q{cMacro},q{
					Push("{", structuredBlock) 	~ Push("(", structuredList)~
					Push("[", structuredIndex) 	~ Push("$(", interpolationBlock)~
					Push(`"`, cString) 	~ Push(`'`, cChar) ~
					Push("/*", cComment) 	~ Trans("//", slashComment)~
					Ignore("\\\n \\\r\n") ~ Pop(NewLineTokens)
				},q{},q{Pop(EOFTokens)}],
				[],
				[q{},q{unstructured},q{Trans("", unstructured)},q{},q{}],
			]))
		) .GEN!q{
			GEN_StructureScanner
			(
				q{
					enum EnableCMacroDetection = true; 
					
					enum NewLineTokens 	= "\r\n \r \n \u2028 \u2029",
					EOFTokens 	= "\0" /+"\x1A" not supported because pcmpstri limit.+/,
					EOF 	= Trans(EOFTokens, State.unstructured)
					/+Note: This is NOT the place to implement __EOF__ handling.+/; 
					
					string CWD(string s)
					{
						//append all string literal character size specifiers to a token
						return s.split(" ").map!((a)=>([a~"c", a~"w", a~"d", a])).join.join(" "); 
					} 
				}
			)
			
			/+
				Enter	A single /+Code: string+/ literal or nothing.  The are used to generate 
					EntryTransitions. These tokens can start scopes from structural blocks.
				State	The /+Code: identifier+/ of the enum member.
				Transitions 	An expression of type /+Code: Transition[]+/
						Error(sym)	If symbol is found, the scanning stops and an error raised.
						Ignore(sym)	Step over these symbols, do nothing.
						Trans(sym, state)	If symbol found, it will transition to the new state.
						Push(sym, state)	If symbol found, enters a new nested scope.
						Pop(sym)	If symbol found, exists the current scope.
						sym	Can be a single symbol or multiple symbols 
						separated by space.
							If the symbol is an empty string, it means the 
							whole remaining text.
							Examples: /+Code: "+" "+= +"+/ //the order is important.
				Leave	An expression of a symbol string.  It's generates a Pop() transition.
				EOF handling 	An expression of type /+Code: Transition[]+/.
			+/
		}); 
	} 
	
	
	alias VLangScanner = StructureScanner_VLang.scanner; 
	struct StructureScanner_VLang
	{
		mixin((
			(表([
				[q{/+Note: Enter+/},q{/+Note: State+/},q{/+Note: Transitions+/},q{/+Note: Leave+/},q{/+Note: EOF handling+/}],
				[q{"{"},q{vStructuredBlock},q{Error("] )") ~ EntryTransitions},q{"}"},q{EOF}],
				[q{"("},q{vStructuredList},q{Error("] }") ~ EntryTransitions},q{")"},q{EOF}],
				[q{"["},q{vStructuredIndex},q{Error(") }") ~ EntryTransitions},q{"]"},q{EOF}],
				[],
				[q{"//"},q{vSlashComment},q{Pop(NewLineTokens)},q{},q{Pop(EOFTokens)}],
				[q{"/*"},q{vComment},q{
					Push("/*", vComment) ~ Ignore(`//`)
					/+-> vlib\v\tests\nested_multiline_comments_test.v+/
				},q{"*/"},q{EOF}],
				[],
				[q{"`"},q{vRune},q{Ignore(r"\\ \`")},q{"`"},q{EOF}],
				[q{`r'`},q{vRawString1},q{},q{`'`},q{EOF}],
				[q{`r"`},q{vRawString2},q{},q{`"`},q{EOF}],
				[q{"'"},q{vString1},q{Push("${", vInterpolationBlock) ~ Ignore(`\\ \' \$`)},q{"'"},q{EOF}],
				[q{`"`},q{vString2},q{Push("${", vInterpolationBlock) ~ Ignore(`\\ \" \$`)},q{`"`},q{EOF}],
				[q{"${"},q{vInterpolationBlock},q{Error("] )") ~ EntryTransitions},q{"}"},q{EOF}],
				[],
				[q{},q{unstructured},q{Trans("", unstructured)},q{},q{}],
			]))
		) .GEN!q{
			GEN_StructureScanner
			(
				q{
					enum NewLineTokens 	= "\r\n \r \n \u2028 \u2029",
					EOFTokens 	= "\0",
					EOF 	= Trans(EOFTokens, State.unstructured); 
				}
			)
		}); 
	} 
	
	bool isValidVLang(string src)
	{ return VLangScanner(src).all!"a.valid"; } 
	File[] discoverDLangModules(File mainFile)
	{
		/+Using old tech from DIDE+/
		
		static struct SourceCache
		{
			static struct Content
			{
				File file; 
				string sourceText; 
				Parser parser; 
				
				this(File file_)
				{
					file = file_; 
					sourceText = file.readStr(false); 
					sourceText = preprocessMultilineCMacros(sourceText, file); 
					parser = new Parser(); 
					parser.tokenize(file.fullName, sourceText); 
					//if(parser.wasError) WARN(parser.errorStr); 
				} 
			} 
			Content[File] cache; 
			
			Content* access(File file)
			{
				auto ch = file in cache; 
				if(!ch) {
					cache[file] = Content(file); 
					ch = file in cache; 
				}
				return ch; 
			} 
		} 
		
		static class ModuleInfo
		{
			File file; 
			File[] importedFiles; 
			
			this(SourceCache.Content* content)
			{ file = content.file; } 
		} 
		
		static struct ModuleFinder
		{
			File mainFile; 
			Path mainPath; 
			ModuleInfo[] modules; 
			SourceCache sourceCache; 
			
			void processSourceFile(File file)
			{
				if(modules.map!((m)=>(m.file)).canFind(file)) return; 
				
				enforce(file.exists, format(`File not found: "%s"`, file)); 
				
				auto 	actCachedSource 	= sourceCache.access(file)/+parses only once+/,
					actModuleInfo 	= new ModuleInfo(actCachedSource); 
				modules ~= actModuleInfo; 
				
				// resolve imports to files, then recurse
				foreach(const imp; actCachedSource.parser.importDecls)
				{
					if(imp.isUserModule)
					{
						if(
							const f = imp.resolveFile(
								mainPath, file.fullName, 
								mustExist: true
							)
						)
						{ actModuleInfo.importedFiles.addIfCan(f); }
					}
				}
				
				foreach(imp; actModuleInfo.importedFiles)
				processSourceFile(imp); 
			} 
		} 
		
		enforce(mainFile.exists); 
		ModuleFinder mf; 
		mf.mainPath = mainFile.path; 
		DPaths.importPaths = [`c:\d\libs\`]; 
		mf.processSourceFile(mainFile); 
		return mf.modules.map!"a.file".array; 
	} 
	
	
	string preprocessMultilineCMacros	(string sourceText, File file = File.init)
	{
		/+Removes backslashes from line ends and enfolds multiline macros into {} blocks that are compatible with DLangScanner.+/
		
		if(file && !file.extIs("c", "cpp", "h", "hpp", "glsl", "ino", "slang")) return sourceText; 
		
		enum PossibleMultilineDirectives = ["define", "if", "elif"]; 
		
		///It checks if it's on a line ending `\` and the previous line is NOT ending with `\`.
		bool atMultilineMacro(size_t i)
		{
			assert(i+1 < sourceText.length, "Must ensure this from outside!"); 
			if(sourceText[i]=='\\' && sourceText[i+1].among('\n', '\r'))
			{
				foreach_reverse(j; 0..i)
				{
					/+Supports: \n \r\n \r+/
					if(sourceText[j]=='\n')	return sourceText.get(j-1-(sourceText.get(j-1)=='\r'))!='\\'; 
					else if(sourceText[j]=='\r')	return sourceText.get(j-1)!='\\'; 
				}
				return true/+This is the very first line, so it can be a start.+/; 
			}
			return false; 
		} 
		
		
		auto multilineMacroPositions = 	iota((cast(sizediff_t)(sourceText.length))-1)
			.filter!atMultilineMacro.cache
		/+
			This range returns all the positions of sourceText rows 
			that ends with \ and contains a #.
			The returned position is at the \ character, the last char in the row.
		+/; 
		
		if(multilineMacroPositions.empty) return sourceText/+nothing to change+/; 
		
		char[] res = sourceText.dup; 
		
		foreach(pos; multilineMacroPositions)
		{
			try
			{
				enforce(sourceText.get(pos)=='\\', "Backslash expected."); 
				
				sizediff_t findMarkPos()
				{
					sizediff_t markPos = -1; 
					foreach_reverse(j; 0..pos)
					{
						const ch = sourceText[j]; 
						if(ch=='#') markPos = j; 
						else if(ch.among('\r', '\n')) break; 
					}
					return markPos; 
				} 
				
				const startPos = findMarkPos; 
				enforce(startPos>=0, "Can't find start of macro."); 
				
				//Only process valid directives.  Other #things can be parameters.
				if(!startsWithKeyword!(PossibleMultilineDirectives)(sourceText[startPos+1..$]))
				continue; 
				
				sizediff_t seekNextLine(sizediff_t start)
				{
					foreach(j; start..sourceText.length)
					{
						const ch = sourceText[j]; 
						if(ch=='\n') return j+1; 
						if(ch=='\r') return j+1+(sourceText.get(j+1)=='\n'); 
					}
					return sourceText.length; /+eof+/
				} 
				
				string stripNL(string s)
				=> s.withoutEnding('\n').withoutEnding('\r'); 
				
				bool hasBackslashAtEnd(size_t pos)
				=> stripNL(sourceText[0..pos]).endsWith('\\'); 
				
				size_t[] linePositions = [startPos]; 
				do {
					const nextPos = seekNextLine(linePositions.back); 
					if(nextPos<=linePositions.back/+eof+/) break; 
					linePositions ~= nextPos; 
				}
				while(hasBackslashAtEnd(linePositions.back)); 
				
				static if((常!(bool)(0)))
				LOG(
					file, "\n--------------------\n"~
					linePositions.slide!(No.withPartial)(2)
					.map!((a)=>(stripNL(sourceText[a[0]..a[1]]))).join('\n')
					~"\n--------------------"
				); 
				
				enforce(linePositions.length>=3, "Can't find at least 2 macro lines."); 
				
				{
					size_t openingPos; 
					foreach(i; linePositions[0]..linePositions[1])
					if(res[i].among(' ', '\t', '\\')) { openingPos = i; break; }
					enforce(openingPos, "Can't locate opening pos."); 
					res[openingPos] = '{'; 
				}
				
				void stepBackNL(ref size_t p)
				{
					const p0 = p; 
					if(p>0 && res[p]=='\n') p--; 
					if(p>0 && res[p]=='\r') p--; 
					enforce(p!=p0, "Unable to step back on NewLine."); 
				} 
				
				size_t backslashPos; 
				foreach(a; linePositions[1..$-1])
				{
					backslashPos = a-1; 
					stepBackNL(backslashPos); 
					if(res[backslashPos]!='\\') backslashPos = 0; 
					
					if(backslashPos) res[backslashPos] = ' '; 
				}
				
				enforce(backslashPos, "Can't locate ending pos"); 
				
				size_t endPos = linePositions.back-1; 
				stepBackNL(endPos); 
				res[backslashPos..endPos+1] = res[backslashPos+1..endPos+1]~'}'; 
				
				static if((常!(bool)(0)))
				LOG(
					file, "\n--------------------\n"~
					res[linePositions.front..linePositions.back].idup~
					"\n--------------------"
				); 
				
			}
			catch(Exception e) { WARN("Error processing macro: ", file, pos, e.simpleMsg); }
		}
		
		
		return (cast(string)(res)); 
	} 
}