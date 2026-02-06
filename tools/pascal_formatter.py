#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Pascal Code Formatter - 支持中文的 Delphi/Pascal 代码格式化工具
兼容 ptop 命令行接口
"""

import sys
import os
import re
import argparse

class PascalFormatter:
    def __init__(self):
        self.indent_size = 2
        self.keywords = {
            'and', 'array', 'as', 'asm', 'begin', 'case', 'class', 'const',
            'constructor', 'destructor', 'dispinterface', 'div', 'do', 'downto',
            'else', 'end', 'except', 'exports', 'file', 'finalization', 'finally',
            'for', 'function', 'goto', 'if', 'implementation', 'in', 'inherited',
            'initialization', 'inline', 'interface', 'is', 'label', 'library',
            'mod', 'nil', 'not', 'object', 'of', 'or', 'out', 'packed', 'procedure',
            'program', 'property', 'raise', 'record', 'repeat', 'resourcestring',
            'set', 'shl', 'shr', 'string', 'then', 'threadvar', 'to', 'try', 'type',
            'unit', 'until', 'uses', 'var', 'while', 'with', 'xor',
            'private', 'protected', 'public', 'published', 'strict',
            'override', 'virtual', 'abstract', 'dynamic', 'overload', 'reintroduce',
            'external', 'forward', 'read', 'write', 'default', 'stored', 'nodefault',
            'true', 'false', 'self', 'result'
        }
        
    def detect_encoding(self, file_path):
        encodings = ['utf-8-sig', 'utf-8', 'gbk', 'gb2312', 'latin-1']
        for enc in encodings:
            try:
                with open(file_path, 'r', encoding=enc) as f:
                    f.read()
                return enc
            except:
                continue
        return 'utf-8'
    
    def read_file(self, file_path):
        encoding = self.detect_encoding(file_path)
        with open(file_path, 'r', encoding=encoding) as f:
            return f.read(), encoding
    
    def write_file(self, file_path, content, encoding='utf-8'):
        with open(file_path, 'w', encoding=encoding, newline='') as f:
            f.write(content)

    def tokenize_line(self, line):
        tokens = []
        i = 0
        while i < len(line):
            ch = line[i]
            
            if ch == "'":
                start = i
                i += 1
                while i < len(line):
                    if line[i] == "'":
                        if i + 1 < len(line) and line[i+1] == "'":
                            i += 2
                        else:
                            i += 1
                            break
                    else:
                        i += 1
                tokens.append(('STRING', line[start:i]))
                continue
            
            if ch == '/' and i + 1 < len(line) and line[i+1] == '/':
                tokens.append(('COMMENT', line[i:]))
                break
            
            if ch == '{':
                start = i
                i += 1
                while i < len(line) and line[i] != '}':
                    i += 1
                if i < len(line):
                    i += 1
                tokens.append(('COMMENT', line[start:i]))
                continue
            
            if ch in ' \t':
                i += 1
                continue
            
            if i + 1 < len(line):
                two = line[i:i+2]
                if two in (':=', '<>', '<=', '>=', '(*', '*)'):
                    tokens.append(('OP', two))
                    i += 2
                    continue
            
            if ch in '+-*/=<>:;,.()[]@^':
                tokens.append(('OP', ch))
                i += 1
                continue
            
            if ch.isalpha() or ch == '_':
                start = i
                while i < len(line) and (line[i].isalnum() or line[i] == '_'):
                    i += 1
                word = line[start:i]
                if word.lower() in self.keywords:
                    tokens.append(('KEYWORD', word))
                else:
                    tokens.append(('IDENT', word))
                continue
            
            if ch.isdigit() or (ch == '$'):
                start = i
                i += 1
                while i < len(line) and (line[i].isalnum() or line[i] == '.'):
                    i += 1
                tokens.append(('NUMBER', line[start:i]))
                continue
            
            if ch == '#':
                start = i
                i += 1
                while i < len(line) and (line[i].isdigit()):
                    i += 1
                tokens.append(('CHAR', line[start:i]))
                continue
            
            tokens.append(('OTHER', ch))
            i += 1
        
        return tokens

    def format_keyword(self, word):
        if word.lower() in self.keywords:
            return word[0].upper() + word[1:].lower()
        return word
    
    def format_line_tokens(self, tokens):
        result = []
        prev_type = None
        prev_value = None
        
        for ttype, value in tokens:
            if ttype == 'KEYWORD':
                value = self.format_keyword(value)
            
            need_space = False
            
            if result:
                # 赋值运算符前后加空格
                if ttype == 'OP' and value in (':=', '<>', '<=', '>=', '=', '<', '>', '+', '-', '*', '/'):
                    need_space = True
                elif prev_type == 'OP' and prev_value in (':=', '<>', '<=', '>=', '=', '<', '>', '+', '-', '*', '/'):
                    need_space = True
                # 逗号后加空格
                elif prev_type == 'OP' and prev_value == ',':
                    need_space = True
                # 冒号后加空格（但不是 :=）
                elif prev_type == 'OP' and prev_value == ':' and not (ttype == 'OP' and value == '='):
                    need_space = True
                # 关键字/标识符之间加空格
                elif prev_type in ('KEYWORD', 'IDENT', 'NUMBER', 'STRING', 'CHAR') and ttype in ('KEYWORD', 'IDENT', 'NUMBER', 'STRING', 'CHAR'):
                    need_space = True
                # 关键字后跟标识符
                elif prev_type == 'KEYWORD' and ttype == 'IDENT':
                    need_space = True
                # 关键字后跟左括号（某些情况）
                elif prev_type == 'KEYWORD' and ttype == 'OP' and value == '(' and prev_value.lower() not in ('if', 'while', 'for', 'with', 'case'):
                    need_space = False
            
            # 不加空格的情况
            if prev_type == 'OP' and prev_value in ('(', '[', '@', '^', '.'):
                need_space = False
            if ttype == 'OP' and value in (')', ']', ';', ',', '.', '^'):
                need_space = False
            if ttype == 'OP' and value == '(' and prev_type == 'IDENT':
                need_space = False
            if ttype == 'OP' and value == '[' and prev_type == 'IDENT':
                need_space = False
            # 负号
            if ttype == 'OP' and value == '-' and prev_type == 'OP' and prev_value in ('(', '[', ',', ':=', '=', '<', '>', '+', '-', '*', '/'):
                need_space = False
            
            if need_space:
                result.append(' ')
            
            result.append(value)
            prev_type = ttype
            prev_value = value
        
        return ''.join(result)

    def get_first_keyword(self, line):
        stripped = line.strip()
        match = re.match(r'^([a-zA-Z_]\w*)', stripped)
        if match:
            return match.group(1).lower()
        return None
    
    def ends_with_keyword(self, line, keywords):
        stripped = line.rstrip()
        for kw in keywords:
            pattern = r'\b' + kw + r'\s*$'
            if re.search(pattern, stripped, re.IGNORECASE):
                return True
        return False

    def format_code(self, content):
        lines = content.replace('\r\n', '\n').replace('\r', '\n').split('\n')
        result = []
        indent = 0
        pending_dedent = False
        
        for line in lines:
            stripped = line.strip()
            
            if not stripped:
                result.append('')
                continue
            
            first_kw = self.get_first_keyword(stripped)
            current_indent = indent
            
            if first_kw in ('end', 'until'):
                current_indent = max(0, current_indent - 1)
                indent = current_indent
            
            if first_kw in ('else', 'except', 'finally', 'private', 'public', 'protected', 'published', 'strict'):
                current_indent = max(0, current_indent - 1)
            
            if pending_dedent:
                if first_kw not in ('begin',):
                    current_indent = max(0, current_indent - 1)
                    indent = current_indent
                pending_dedent = False
            
            tokens = self.tokenize_line(stripped)
            formatted = self.format_line_tokens(tokens)
            
            indented = ' ' * (current_indent * self.indent_size) + formatted
            result.append(indented)
            
            if first_kw in ('begin', 'try', 'repeat', 'case', 'asm'):
                indent += 1
            
            lower = stripped.lower()
            if re.search(r'=\s*class\b', lower) or re.search(r'=\s*record\b', lower):
                if not re.search(r'\bend\s*;', lower):
                    indent += 1
            
            if self.ends_with_keyword(stripped, ['then', 'do', 'of']):
                indent += 1
                pending_dedent = True
        
        return '\r\n'.join(result)

    def format_file(self, input_path, output_path=None):
        if input_path.lower().endswith('.dfm'):
            content, encoding = self.read_file(input_path)
            if output_path:
                self.write_file(output_path, content, encoding)
            else:
                sys.stdout.write(content)
            return
        
        content, encoding = self.read_file(input_path)
        formatted = self.format_code(content)
        
        if output_path:
            self.write_file(output_path, formatted, encoding)
        else:
            sys.stdout.write(formatted)


def main():
    parser = argparse.ArgumentParser(description='Pascal Code Formatter')
    parser.add_argument('input', nargs='?', help='Input file')
    parser.add_argument('output', nargs='?', help='Output file')
    parser.add_argument('-c', '--config', help='Config file (ptop compatible)')
    parser.add_argument('-i', '--indent', type=int, default=2, help='Indent size')
    
    args = parser.parse_args()
    
    if not args.input:
        content = sys.stdin.read()
        formatter = PascalFormatter()
        formatter.indent_size = args.indent
        formatted = formatter.format_code(content)
        sys.stdout.write(formatted)
        return
    
    if not os.path.exists(args.input):
        print(f'Error: File not found: {args.input}', file=sys.stderr)
        sys.exit(1)
    
    formatter = PascalFormatter()
    formatter.indent_size = args.indent
    formatter.format_file(args.input, args.output)


if __name__ == '__main__':
    main()
