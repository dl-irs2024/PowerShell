- In WPF ListView binding from PowerShell, do not wrap Generic.List objects with @(...). Assign the list directly to ItemsSource; @($list) creates an array containing the list and can throw "Argument types do not match".

- For Excel metadata via COM, prefer BuiltinDocumentProperties numeric indexes (Comments=6, Subject=2) over English property names because localized Office installs can break name-based lookups/writes.
- In PowerShell scripts, helper functions needed by WPF event handlers must be defined before calling ShowDialog(); function declarations below ShowDialog are not executed until the window closes and can cause "term not recognized" at click time.

- Prefer [xml] cast + XmlNodeReader for runtime XAML strings in PowerShell 5.1; avoid StringReader constructor paths that can fail in user environments.
- Keep bulk refresh operations metadata-only on UI thread; do not call COM-heavy comment readers during full-list refresh.

- For runtime `[xml]` XAML strings, create `XmlNodeReader` from `DocumentElement` via `[System.Xml.XmlNodeReader]::new([System.Xml.XmlNode]$xml.DocumentElement)` to avoid constructor resolution failures seen with `New-Object System.Xml.XmlNodeReader $xml` in some hosts.

- In PowerShell WPF DataGrid bound to DataTable.DefaultView, use binding path syntax with indexer (`[$name]`) instead of direct property name to handle CSV headers with spaces/special chars and avoid runtime binding exceptions that can terminate the UI.

- For session log append tasks, read the tail of WpfJpegViewer.Chat.md and append a new dated session block at the end; avoid rewriting prior sections because this file is cumulative and manually curated.