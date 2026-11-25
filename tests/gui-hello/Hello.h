// Be API classes for gui-hello.swift. Swift cannot import BApplication or BWindow (they are
// non-copyable, and attributes on them do not stick), nor subclass them, so these subclasses are
// immortal foreign references that wrap the calls main needs.
#pragma once
#include <Application.h>
#include <StringView.h>
#include <Window.h>
#include <swift/bridging>

class SWIFT_IMMORTAL_REFERENCE HelloApp : public BApplication {
public:
	static HelloApp *create(const char *signature) { return new HelloApp(signature); }
	void run() { Run(); }

private:
	HelloApp(const char *signature) : BApplication(signature) {}
};

class SWIFT_IMMORTAL_REFERENCE HelloWindow : public BWindow {
public:
	static HelloWindow *create(const char *title) { return new HelloWindow(title); }
	void addLabel(const char *text) { AddChild(new BStringView(BRect(20, 20, 280, 60), "label", text)); }
	void show() { Show(); }
	// Closing the window quits the app.
	bool QuitRequested() override
	{
		be_app->PostMessage(B_QUIT_REQUESTED);
		return true;
	}

private:
	HelloWindow(const char *title)
		: BWindow(BRect(100, 100, 400, 200), title, B_TITLED_WINDOW, B_NOT_RESIZABLE) {}
};
