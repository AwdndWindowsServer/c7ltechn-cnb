#!/usr/bin/env python3
"""
AOSP / LineageOS repo manifest 排序工具。

把最高优先级项目、带 clone-depth 的项目排到前面，其余项目保持原有相对顺序。

实现方式不是「解析 XML 再重新序列化」，而是在原始字节流里精确定位
<manifest> 下的顶层 <project> 块，只置换这些块的位置。因此下列内容
全部按原始字节保留（且非 project 元素连位置都不变）：

  * XML 声明（引号、大小写）、BOM、编码写法、换行符、行尾空格
  * 注释、处理指令、CDATA、DOCTYPE
  * <include>、<remote>、<default>、<superproject>、<contactinfo>、
    <repo-hooks>、<remove-project>、<extend-project> 等所有非 project 元素
  * project 的属性顺序 / 引号风格 / 缩进，以及 <linkfile>、<copyfile> 等子元素

排序完成后会做字节级与语义级双重校验，校验不通过则不写入文件。
"""

from __future__ import annotations

import argparse
import os
import tempfile
from collections import Counter
from xml.etree import ElementTree
from xml.parsers import expat

# 需要最高优先级的项目名称（按此顺序）
PRIORITY_PROJECTS = (
    'build/build',
    'LineageOS/android_build',
    'LineageOS/android_frameworks_base',
    'build/bazel',
    'platform/external/deqp',
    'platform/prebuilts/rust',
    'platform/prebuilts/clang/host/linux-x86',
)


def _local_name(tag):
    """返回元素的本地名；注释 / 处理指令返回空串。"""
    if not isinstance(tag, str):
        return ''
    return tag.rpartition('}')[2].rpartition(':')[2]


def _scan_tag(data, pos):
    """pos 指向 '<'，返回 (标签结束位置, 是否自闭合)。

    扫描时跳过引号内的 '>' 和 '/'，避免属性值里出现 'x>y' / 'foo/' 时误判。
    """
    quote = b''
    last = b''
    for i in range(pos + 1, len(data)):
        ch = data[i:i + 1]
        if quote:
            if ch == quote:
                quote = b''
            continue
        if ch == b'>':
            return i + 1, last == b'/'
        if ch in (b'"', b"'"):
            quote = ch
        elif ch not in b' \t\r\n':
            last = ch
    raise ValueError('XML 标签没有闭合')


def _collect(data):
    """定位 <manifest> 下所有顶层元素的字节范围。

    返回 (header_end, elements, tail_start)。每个 element 含：
      tag / attrs / start / end / unit_start
    unit = data[unit_start:end] = 「前导空白与注释 + 元素本身」，
    所有 unit 首尾相接，恰好覆盖 header_end .. tail_start。
    注意 project 可以带 <linkfile> 等子元素，此时 end 取结束标签之后。
    """
    parser = expat.ParserCreate()
    depth = 0
    root_start = None
    opened = []
    elements = []

    def start(name, attrs):
        nonlocal depth, root_start
        if depth == 0:
            root_start = parser.CurrentByteIndex
            if _local_name(name) != 'manifest':
                raise ValueError(f'根元素不是 <manifest>：{name}')
        if depth == 1:
            pos = parser.CurrentByteIndex
            tag_end, self_closing = _scan_tag(data, pos)
            opened.append({
                'tag': name,
                'attrs': dict(attrs),
                'start': pos,
                'tag_end': tag_end,
                'self_closing': self_closing,
            })
        depth += 1

    def end(name):
        nonlocal depth
        depth -= 1
        if depth == 1:
            info = opened.pop()
            # 自闭合：结束位置就是起始标签末尾。
            # 成对标签：expat 的 CurrentByteIndex 指向 '</tag>' 的 '<'。
            info['end'] = (info['tag_end'] if info['self_closing']
                           else _scan_tag(data, parser.CurrentByteIndex)[0])
            elements.append(info)

    parser.StartElementHandler = start
    parser.EndElementHandler = end
    parser.Parse(data, True)

    if root_start is None:
        raise ValueError('文件中没有 <manifest> 根元素')

    header_end = _scan_tag(data, root_start)[0]
    prev = header_end
    for info in elements:
        info['unit_start'] = prev
        prev = info['end']
    return header_end, elements, prev


def _sort_key(info, index):
    name = info['attrs'].get('name', '')
    if name in PRIORITY_PROJECTS:
        return (0, PRIORITY_PROJECTS.index(name))
    if 'clone-depth' in info['attrs']:
        return (1, index)
    return (2, index)


def _units(data, elements):
    return [data[e['unit_start']:e['end']] for e in elements]


def _reorder(data):
    """只置换顶层 project 块，其余字节原样输出。"""
    header_end, elements, tail_start = _collect(data)
    units = _units(data, elements)

    slots = [i for i, e in enumerate(elements) if _local_name(e['tag']) == 'project']
    order = sorted(slots, key=lambda i: _sort_key(elements[i], i))
    moved = dict(zip(slots, (units[src] for src in order)))

    result = bytearray(data[:header_end])
    for i, unit in enumerate(units):
        result += moved.get(i, unit)
    result += data[tail_start:]
    return bytes(result)


def _fingerprint(data):
    """用 ElementTree 独立做语义校验（保留注释 / 处理指令）。

    允许注释随其后的 project 块一起移动，所以注释按多重集比较；
    非 project 元素则要求顺序与内容完全一致。
    """
    builder = ElementTree.TreeBuilder(insert_comments=True, insert_pis=True)
    root = ElementTree.fromstring(data, parser=ElementTree.XMLParser(target=builder))

    def sig(elem):
        tag = elem.tag if isinstance(elem.tag, str) else getattr(elem.tag, '__name__', repr(elem.tag))
        return (tag, tuple(sorted(elem.attrib.items())), elem.text or '',
                tuple(sig(child) for child in elem))

    def notes(elem):
        if not isinstance(elem.tag, str):
            yield sig(elem)
        for child in elem:
            yield from notes(child)

    children = [c for c in root if isinstance(c.tag, str)]
    others = tuple(sig(c) for c in children if _local_name(c.tag) != 'project')
    projects = tuple(sorted(repr(sig(c)) for c in children
                            if _local_name(c.tag) == 'project'))
    all_notes = tuple(sorted(repr(s) for s in notes(root)))
    return (root.tag, tuple(sorted(root.attrib.items())), others, projects, all_notes)


def _verify(original, result):
    """校验：头尾、所有非 project 内容字节不变，project 块只是重排。"""
    o_header, o_elements, o_tail = _collect(original)
    n_header, n_elements, n_tail = _collect(result)

    if len(o_elements) != len(n_elements):
        raise ValueError('校验失败：顶层元素数量发生变化')
    if original[:o_header] != result[:n_header] or original[o_tail:] != result[n_tail:]:
        raise ValueError('校验失败：XML 声明、文件头尾或 </manifest> 被改动')

    o_units = _units(original, o_elements)
    n_units = _units(result, n_elements)
    for i, (o, n) in enumerate(zip(o_elements, n_elements)):
        o_is_project = _local_name(o['tag']) == 'project'
        n_is_project = _local_name(n['tag']) == 'project'
        if o_is_project != n_is_project:
            raise ValueError(f'校验失败：第 {i} 个顶层元素的类型发生变化')
        if not o_is_project and o_units[i] != n_units[i]:
            raise ValueError(f'校验失败：非 project 元素 {o["tag"]} 的内容或位置被改动')

    o_projects = Counter(o_units[i] for i, e in enumerate(o_elements)
                         if _local_name(e['tag']) == 'project')
    n_projects = Counter(n_units[i] for i, e in enumerate(n_elements)
                         if _local_name(e['tag']) == 'project')
    if o_projects != n_projects:
        raise ValueError('校验失败：project 块集合发生变化（内容丢失或重复）')

    if _fingerprint(original) != _fingerprint(result):
        raise ValueError('校验失败：语义校验不一致（元素、属性或注释有变化）')


def _write_atomic(path, data):
    """原子写入，保留原文件权限；若 path 是软链接则写入其目标文件。"""
    target = os.path.realpath(path)
    directory = os.path.dirname(os.path.abspath(target))
    fd, tmp = tempfile.mkstemp(prefix='.repo_sort_', suffix='.tmp', dir=directory)
    try:
        with os.fdopen(fd, 'wb') as f:
            f.write(data)
        try:
            os.chmod(tmp, os.stat(target).st_mode & 0o7777)
        except FileNotFoundError:
            pass
        os.replace(tmp, target)
    except BaseException:
        try:
            os.unlink(tmp)
        except FileNotFoundError:
            pass
        raise


def sort_manifest(input_file='default.xml', output_file='default.xml', check_only=False):
    """排序 manifest 文件；校验通过后才写入。

    Args:
        input_file: 输入文件路径
        output_file: 输出文件路径（可与输入相同）
        check_only: 仅校验并输出统计，不写文件
    """
    with open(input_file, 'rb') as f:
        original = f.read()

    result = _reorder(original)
    _verify(original, result)

    _, elements, _ = _collect(original)
    projects = [e for e in elements if _local_name(e['tag']) == 'project']
    priority = [e for e in projects if e['attrs'].get('name', '') in PRIORITY_PROJECTS]
    shallow = [e for e in projects if 'clone-depth' in e['attrs']
               and e['attrs'].get('name', '') not in PRIORITY_PROJECTS]
    others = [e for e in projects if 'clone-depth' not in e['attrs']
              and e['attrs'].get('name', '') not in PRIORITY_PROJECTS]
    kept = Counter(_local_name(e['tag']) for e in elements
                   if _local_name(e['tag']) != 'project')

    print('校验通过：XML 声明 / 注释 / 处理指令 / include 等全部按原始字节保留')
    if not check_only:
        _write_atomic(output_file, result)
        print(f'排序完成，已写入：{output_file}')
    else:
        print('排序完成（--check，未写入文件）')
    print(f'最高优先级项目: {len(priority)}')
    for e in priority:
        print(f'  - {e["attrs"].get("name")}')
    print(f'带 clone-depth 的项目: {len(shallow)}')
    print(f'其他项目: {len(others)}')
    print(f'总计: {len(projects)}')
    print('原样保留的非 project 元素: '
          + (', '.join(f'{k}={v}' for k, v in sorted(kept.items())) or '无'))


def main():
    parser = argparse.ArgumentParser(description='AOSP manifest 排序（无损重排 project）')
    parser.add_argument('input', nargs='?', default='default.xml', help='输入 manifest')
    parser.add_argument('output', nargs='?', default=None, help='输出 manifest，默认原地写回')
    parser.add_argument('--check', action='store_true', help='只校验与统计，不写文件')
    args = parser.parse_args()
    output = args.output if args.output is not None else args.input
    sort_manifest(args.input, output, check_only=args.check)


if __name__ == '__main__':
    main()
