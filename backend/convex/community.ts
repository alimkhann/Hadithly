import {
  internalMutation,
  mutation,
  query,
} from "./_generated/server";
import { v } from "convex/values";
import { optionalIdentity, requireIdentity } from "./lib/identity";
import { acceptTranslationReport } from "./evidenceCases";

export const insertReport = internalMutation({
  args: {
    translationId: v.id("translations"),
    reporterUserId: v.optional(v.id("users")),
    reason: v.string(),
  },
  handler: async (ctx, args) => {
    if (!args.reporterUserId || !await ctx.db.get(args.reporterUserId)) throw new Error("Sign in is required");
    await acceptTranslationReport(ctx, { ...args, reporterUserId: args.reporterUserId });
  },
});

export const canModerate = query({
  args: {},
  handler: async (ctx) => {
    const identity = await optionalIdentity(ctx);
    if (!identity) return false;
    const user = await ctx.db
      .query("users")
      .withIndex("by_clerk_id", (q) => q.eq("clerkId", identity.clerkId))
      .unique();
    return user?.isAdmin === true;
  },
});

export const approveSubmission = mutation({
  args: { submissionId: v.id("communitySubmissions") },
  handler: async (): Promise<never> => {
    throw new Error("Publication requires the evidence review pipeline.");
  },
});

export const rejectSubmission = mutation({
  args: { submissionId: v.id("communitySubmissions") },
  handler: async (): Promise<never> => {
    throw new Error("Rejection requires the evidence exception pipeline.");
  },
});

export const setAdmin = internalMutation({
  args: { clerkId: v.string(), isAdmin: v.boolean() },
  handler: async (ctx, args) => {
    const user = await ctx.db
      .query("users")
      .withIndex("by_clerk_id", (q) => q.eq("clerkId", args.clerkId))
      .unique();
    if (!user) throw new Error("User not found");
    await ctx.db.patch(user._id, { isAdmin: args.isAdmin });
  },
});
