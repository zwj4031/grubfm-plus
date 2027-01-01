# -*- coding: utf-8 -*-
"""分卷合并工具（纯标准库 tkinter）
用法：双击运行，选任意一个 .partXX 文件，自动找齐同目录同名前缀的所有分卷，
按序号合并成原文件；合并成功后可删除分卷（默认删）。
也支持把 .part01 拖到本脚本图标上（需系统关联），或命令行传参。
"""
import hashlib
import os
import re
import sys
import threading
import tkinter as tk
from tkinter import filedialog, messagebox, ttk

PART_RE = re.compile(r"^(?P<base>.+)\.part(?P<num>\d+)$", re.IGNORECASE)


def find_parts(any_part):
    """给定任意一个分卷路径，返回 (原文件名, [分卷路径按序号排序])，缺卷抛 ValueError。"""
    folder = os.path.dirname(os.path.abspath(any_part))
    m = PART_RE.match(os.path.basename(any_part))
    if not m:
        raise ValueError("这不是 .partXX 分卷文件：%s" % os.path.basename(any_part))
    base = m.group("base")
    parts = {}
    for name in os.listdir(folder):
        mm = PART_RE.match(name)
        if mm and mm.group("base").lower() == base.lower():
            parts[int(mm.group("num"))] = os.path.join(folder, name)
    if not parts:
        raise ValueError("同目录下没找到分卷")
    nums = sorted(parts)
    # 序号从 0 或 1 开始都接受，但必须连续
    start = nums[0]
    if start not in (0, 1):
        raise ValueError("分卷序号从 %d 开始，缺前面的卷" % start)
    for i, n in enumerate(nums):
        if n != start + i:
            raise ValueError("缺第 %d 卷（现有：%s）" % (start + i, nums))
    return base, [parts[n] for n in nums]


def merge(parts, out_path, progress=None):
    """合并分卷到 out_path，返回 (总字节数, sha256)。先写 .tmp，成功再改名。"""
    total = sum(os.path.getsize(p) for p in parts)
    done = 0
    h = hashlib.sha256()
    tmp = out_path + ".tmp"
    with open(tmp, "wb") as out:
        for p in parts:
            with open(p, "rb") as f:
                while True:
                    chunk = f.read(1024 * 1024)
                    if not chunk:
                        break
                    out.write(chunk)
                    h.update(chunk)
                    done += len(chunk)
                    if progress:
                        progress(done, total)
    if os.path.getsize(tmp) != total:
        os.remove(tmp)
        raise IOError("合并后大小对不上，已放弃")
    os.replace(tmp, out_path)
    return total, h.hexdigest()


class App(tk.Tk):
    def __init__(self, preset=None):
        super().__init__()
        self.title("分卷合并工具")
        self.geometry("560x340")
        self.minsize(480, 300)
        self.parts = []
        self.base = ""
        self.folder = ""

        frm = ttk.Frame(self, padding=12)
        frm.pack(fill="both", expand=True)
        frm.columnconfigure(0, weight=1)

        ttk.Label(frm, text="选任意一个 .partXX 分卷，自动找齐同目录所有分卷合并：").grid(
            row=0, column=0, sticky="w")
        row = ttk.Frame(frm)
        row.grid(row=1, column=0, sticky="ew", pady=6)
        row.columnconfigure(0, weight=1)
        self.path_var = tk.StringVar()
        ttk.Entry(row, textvariable=self.path_var).grid(row=0, column=0, sticky="ew")
        ttk.Button(row, text="选择分卷…", command=self.pick).grid(row=0, column=1, padx=(6, 0))

        self.info = tk.Text(frm, height=8, wrap="word", state="disabled")
        self.info.grid(row=2, column=0, sticky="nsew", pady=6)
        frm.rowconfigure(2, weight=1)

        self.bar = ttk.Progressbar(frm, mode="determinate", maximum=100)
        self.bar.grid(row=3, column=0, sticky="ew", pady=4)

        bottom = ttk.Frame(frm)
        bottom.grid(row=4, column=0, sticky="ew", pady=(4, 0))
        self.del_var = tk.BooleanVar(value=True)
        ttk.Checkbutton(bottom, text="合并成功后删除分卷", variable=self.del_var).pack(side="left")
        self.btn = ttk.Button(bottom, text="开始合并", command=self.start, state="disabled")
        self.btn.pack(side="right")

        if preset:
            self.load(preset)

    def log(self, text):
        self.info.configure(state="normal")
        self.info.delete("1.0", "end")
        self.info.insert("end", text)
        self.info.configure(state="disabled")

    def pick(self):
        p = filedialog.askopenfilename(
            title="选择任意一个分卷",
            filetypes=[("分卷文件", "*.part*"), ("所有文件", "*.*")])
        if p:
            self.load(p)

    def load(self, path):
        self.path_var.set(path)
        try:
            self.base, self.parts = find_parts(path)
        except Exception as e:
            self.parts = []
            self.btn.configure(state="disabled")
            self.log("不行：%s" % e)
            return
        self.folder = os.path.dirname(self.parts[0])
        lines = ["原文件：%s" % self.base, "共 %d 卷：" % len(self.parts)]
        total = 0
        for p in self.parts:
            size = os.path.getsize(p)
            total += size
            lines.append("  %s  (%.1f MB)" % (os.path.basename(p), size / 1048576))
        lines.append("合并后约 %.1f MB，输出到分卷所在目录。" % (total / 1048576))
        self.log("\n".join(lines))
        self.btn.configure(state="normal")

    def start(self):
        out_path = os.path.join(self.folder, self.base)
        if os.path.exists(out_path):
            if not messagebox.askyesno("已存在", "%s 已存在，覆盖吗？" % self.base):
                return
        self.btn.configure(state="disabled")
        threading.Thread(target=self.work, args=(out_path,), daemon=True).start()

    def work(self, out_path):
        def progress(done, total):
            pct = done * 100 // total if total else 100
            self.after(0, lambda: self.bar.configure(value=pct))
        try:
            total, sha = merge(self.parts, out_path, progress)
        except Exception as e:
            self.after(0, lambda: (messagebox.showerror("合并失败", str(e)),
                                   self.btn.configure(state="normal")))
            return
        deleted = ""
        if self.del_var.get():
            for p in self.parts:
                try:
                    os.remove(p)
                except OSError:
                    pass
            deleted = "\n分卷已删除。"
        msg = "合并完成：%s\n大小 %.1f MB\nSHA256：%s%s" % (
            out_path, total / 1048576, sha, deleted)
        self.after(0, lambda: (self.log(msg), messagebox.showinfo("完成", msg)))


if __name__ == "__main__":
    preset = sys.argv[1] if len(sys.argv) > 1 else None
    App(preset).mainloop()
