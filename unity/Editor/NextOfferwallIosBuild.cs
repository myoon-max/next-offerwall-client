#if UNITY_IOS
using System.IO;
using UnityEditor;
using UnityEditor.Callbacks;
using UnityEditor.iOS.Xcode;
using UnityEditor.iOS.Xcode.Extensions;

/// <summary>
/// Part of NEXT Offerwall Mediation; apps do not use it. After Unity has written the Xcode project it makes sure
/// the core (NextOfferwall.xcframework) is embedded in the app, so that the app finds it when it starts.
/// </summary>
internal static class NextOfferwallIosBuild
{
    private const string FrameworkName = "NextOfferwall.xcframework";

    [PostProcessBuild(900)]
    private static void OnPostProcessBuild(BuildTarget target, string path)
    {
        if (target != BuildTarget.iOS) return;
        string projectPath = PBXProject.GetPBXProjectPath(path);
        var project = new PBXProject();
        project.ReadFromFile(projectPath);

        string app = project.GetUnityMainTargetGuid();
        string framework = project.GetUnityFrameworkTargetGuid();
        string file = FindFile(project, path);
        if (file != null)
        {
            project.AddFileToEmbedFrameworks(app, file);
        }
        // Where the app looks for embedded frameworks.
        project.AddBuildProperty(app, "LD_RUNPATH_SEARCH_PATHS", "@executable_path/Frameworks");
        project.AddBuildProperty(framework, "LD_RUNPATH_SEARCH_PATHS", "@loader_path/Frameworks");
        project.WriteToFile(projectPath);
    }

    /// <summary>The file reference Unity made for the framework, wherever the package was put.</summary>
    private static string FindFile(PBXProject project, string buildPath)
    {
        foreach (string found in Directory.GetDirectories(buildPath, FrameworkName, SearchOption.AllDirectories))
        {
            string relative = found.Substring(buildPath.Length).TrimStart('/', '\\').Replace('\\', '/');
            string guid = project.FindFileGuidByProjectPath(relative);
            if (guid != null) return guid;
        }
        return null;
    }
}
#endif
