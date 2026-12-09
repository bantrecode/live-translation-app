using System;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Diagnostics;
using System.Windows.Forms;
using System.Drawing;

namespace LiveTranslationInstaller
{
    static class Program
    {
        [STAThread]
        static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            // version comes from the embedded package name (LiveTranslation_v1.6.0_..._Portable.zip)
            string version = "";
            foreach (var n in Assembly.GetExecutingAssembly().GetManifestResourceNames())
            {
                var m = System.Text.RegularExpressions.Regex.Match(n, @"_v(\d+(\.\d+)+)");
                if (m.Success) { version = m.Groups[1].Value; break; }
            }

            // Update in place: reuse the folder of an existing install (found through its shortcut) so an update
            // never creates a second copy next to the old one.
            string installDir = FindExistingInstall()
                ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "LiveTranslation");

            var form = new Form
            {
                Text = "Cài đặt Live Translation v" + version,
                Width = 460,
                Height = 220,
                FormBorderStyle = FormBorderStyle.FixedDialog,
                StartPosition = FormStartPosition.CenterScreen,
                MaximizeBox = false,
                MinimizeBox = false
            };

            var lblTitle = new Label
            {
                Text = "Đang cài đặt Live Translation v" + version + "...",
                Font = new Font("Segoe UI", 12, FontStyle.Bold),
                Location = new Point(25, 25),
                AutoSize = true
            };

            var lblStatus = new Label
            {
                Text = "Chuẩn bị giải nén các tập tin chương trình...",
                Font = new Font("Segoe UI", 9),
                Location = new Point(25, 65),
                AutoSize = true
            };

            var progressBar = new ProgressBar
            {
                Location = new Point(25, 95),
                Width = 390,
                Height = 24,
                Style = ProgressBarStyle.Marquee,
                MarqueeAnimationSpeed = 30
            };

            form.Controls.Add(lblTitle);
            form.Controls.Add(lblStatus);
            form.Controls.Add(progressBar);

            var timer = new Timer { Interval = 100 };
            timer.Tick += (s, e) =>
            {
                timer.Stop();
                try
                {
                    lblStatus.Text = "Đang giải nén tập tin vào " + installDir;
                    Application.DoEvents();

                    if (!Directory.Exists(installDir))
                    {
                        Directory.CreateDirectory(installDir);
                    }

                    // Extract embedded zip
                    var assembly = Assembly.GetExecutingAssembly();
                    // the embedded package is named after the version, so find it by suffix instead of a fixed name
                    string resourceName = null;
                    foreach (var n in assembly.GetManifestResourceNames())
                    {
                        if (n.EndsWith("_Portable.zip", StringComparison.OrdinalIgnoreCase)) { resourceName = n; break; }
                    }
                    using (var stream = resourceName == null ? null : assembly.GetManifestResourceStream(resourceName))
                    {
                        if (stream == null)
                        {
                            throw new Exception("Không tìm thấy gói dữ liệu trong bộ cài!");
                        }

                        using (var archive = new ZipArchive(stream))
                        {
                            foreach (var entry in archive.Entries)
                            {
                                string destPath = Path.Combine(installDir, entry.FullName);
                                if (string.IsNullOrEmpty(entry.Name))
                                {
                                    Directory.CreateDirectory(destPath);
                                }
                                else
                                {
                                    string dir = Path.GetDirectoryName(destPath);
                                    if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                                    entry.ExtractToFile(destPath, true);
                                }
                            }
                        }
                    }

                    lblStatus.Text = "Đang tạo phím tắt Desktop & Start Menu...";
                    Application.DoEvents();

                    string exePath = Path.Combine(installDir, "live_translation.exe");
                    CreateShortcut(
                        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Live Translation.lnk"),
                        exePath,
                        installDir
                    );

                    string startMenu = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.StartMenu), "Programs");
                    CreateShortcut(
                        Path.Combine(startMenu, "Live Translation.lnk"),
                        exePath,
                        installDir
                    );

                    lblStatus.Text = "Cài đặt thành công! Đang khởi động Live Translation...";
                    Application.DoEvents();
                    System.Threading.Thread.Sleep(500);

                    Process.Start(new ProcessStartInfo
                    {
                        FileName = exePath,
                        WorkingDirectory = installDir
                    });

                    form.Close();
                }
                catch (Exception ex)
                {
                    MessageBox.Show("Lỗi trong quá trình cài đặt: " + ex.Message, "Cài đặt thất bại", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    form.Close();
                }
            };

            form.Shown += (s, e) => timer.Start();
            Application.Run(form);
        }

        static string FindExistingInstall()
        {
            try
            {
                var candidates = new[]
                {
                    Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.StartMenu), "Programs", "Live Translation.lnk"),
                    Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "Live Translation.lnk"),
                    Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonStartMenu), "Programs", "Live Translation", "Live Translation.lnk"),
                    Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonDesktopDirectory), "Live Translation.lnk"),
                };
                Type shellType = Type.GetTypeFromProgID("WScript.Shell");
                if (shellType == null) return null;
                dynamic shell = Activator.CreateInstance(shellType);
                foreach (var lnk in candidates)
                {
                    if (!File.Exists(lnk)) continue;
                    string target = shell.CreateShortcut(lnk).TargetPath;
                    if (string.IsNullOrEmpty(target) || !File.Exists(target)) continue;
                    if (!Path.GetFileName(target).Equals("live_translation.exe", StringComparison.OrdinalIgnoreCase)) continue;
                    string dir = Path.GetDirectoryName(target);
                    // only reuse a folder we can write to (not Program Files without admin)
                    string probe = Path.Combine(dir, ".lt_write_test");
                    try { File.WriteAllText(probe, "x"); File.Delete(probe); return dir; } catch { }
                }
            }
            catch { }
            return null;
        }

        static void CreateShortcut(string shortcutPath, string targetPath, string workingDir)
        {
            try
            {
                Type shellType = Type.GetTypeFromProgID("WScript.Shell");
                if (shellType == null) return;
                dynamic shell = Activator.CreateInstance(shellType);
                dynamic shortcut = shell.CreateShortcut(shortcutPath);
                shortcut.TargetPath = targetPath;
                shortcut.WorkingDirectory = workingDir;
                shortcut.Description = "Live Translation - Ứng dụng dịch trực tiếp song ngữ";
                shortcut.Save();
            }
            catch { }
        }
    }
}

